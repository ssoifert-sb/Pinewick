/**
 * @description         : SS2-3. Same-day delivery of the RMA number and return instructions:
 *                        - buyer email: RMA number + label link, or home-branch drop-off instructions;
 *                        - Branch Drop-off: email to the branch (Location.Email) with items, quantities and
 *                          the drop-off window, plus a Case in the branch drop-off queue.
 *                        Email failures are logged on the ReturnOrder and never undo the RMA.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
// without sharing: system notification step; creates queue Cases the buyer cannot see.
public without sharing class RmaNotificationService {
    /**
     * @description Sends buyer and branch notifications and opens branch queue Cases.
     * @param records ReturnOrders loaded by RmaReturnMethodService.load(), with ERP_RMA_Number__c set
     */
    public static void notify(List<ReturnOrder> records) {
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        List<Case> branchCases = new List<Case>();
        Id queueId = branchQueueId();
        Date dropoffBy = addBusinessDays(Date.today(), RmaSettings.dropoffWindowDays());

        for (ReturnOrder record : records) {
            Boolean isDropoff = record.Return_Method__c == RmaConstants.METHOD_BRANCH;
            String itemList = itemList(record);

            if (record.ContactId != null) {
                Messaging.SingleEmailMessage buyer = new Messaging.SingleEmailMessage();
                buyer.setTargetObjectId(record.ContactId);
                buyer.setWhatId(record.Id);
                buyer.setSaveAsActivity(true);
                buyer.setSubject('Your return is approved: RMA ' + record.ERP_RMA_Number__c);
                buyer.setPlainTextBody(buyerBody(record, isDropoff, itemList,
                        record.Expected_Dropoff_Date__c != null ? record.Expected_Dropoff_Date__c : dropoffBy));
                emails.add(buyer);
            }

            // SS2-9: a buyer-selected drop-off date wins over the policy window.
            Date expectedBy = record.Expected_Dropoff_Date__c != null ? record.Expected_Dropoff_Date__c : dropoffBy;
            if (isDropoff) {
                String branchName = record.Dropoff_Location__r == null ? '' : record.Dropoff_Location__r.Name;
                String branchBody = 'A customer will drop off a Hazmat return at ' + branchName + '.\n\n'
                        + 'RMA: ' + record.ERP_RMA_Number__c + '\n'
                        + 'Return order: ' + record.ReturnOrderNumber + '\n'
                        + 'Expected by: ' + expectedBy.format() + '\n\n'
                        + 'Items:\n' + itemList;
                if (record.Dropoff_Location__r != null && String.isNotBlank(record.Dropoff_Location__r.Email)) {
                    Messaging.SingleEmailMessage branch = new Messaging.SingleEmailMessage();
                    branch.setToAddresses(new List<String>{ record.Dropoff_Location__r.Email });
                    branch.setWhatId(record.Id);
                    branch.setSaveAsActivity(false);
                    branch.setSubject('Expected drop-off: RMA ' + record.ERP_RMA_Number__c);
                    branch.setPlainTextBody(branchBody);
                    emails.add(branch);
                }
                Case queueEntry = new Case(
                        Subject = 'Branch drop-off expected: RMA ' + record.ERP_RMA_Number__c + ' at ' + branchName,
                        Description = branchBody,
                        AccountId = record.AccountId,
                        ContactId = record.ContactId,
                        Origin = 'Web',
                        // SS2-9: typed and linked so the operations workspace and branch queue can find it.
                        Type = 'Branch Drop-off',
                        Return_Order__c = record.Id,
                        Branch_Location__c = record.Dropoff_Location__c
                );
                if (queueId != null) {
                    queueEntry.OwnerId = queueId;
                }
                branchCases.add(queueEntry);
            }
        }

        if (!branchCases.isEmpty()) {
            insert branchCases;
        }
        if (!emails.isEmpty()) {
            List<ReturnOrder> errors = new List<ReturnOrder>();
            try {
                Messaging.sendEmail(emails, false);
            } catch (Exception e) {
                // e.g. deliverability off in a sandbox. The RMA number is still on the record for the buyer.
                for (ReturnOrder record : records) {
                    errors.add(new ReturnOrder(Id = record.Id, RMA_Submission_Error__c = 'Notification email failed: ' + e.getMessage()));
                }
                update errors;
            }
        }
    }

    @TestVisible
    private static String buyerBody(ReturnOrder record, Boolean isDropoff, String itemList, Date dropoffBy) {
        String body = 'Your return ' + record.ReturnOrderNumber + ' has RMA number ' + record.ERP_RMA_Number__c + '.\n\n'
                + 'Items:\n' + itemList + '\n';
        if (isDropoff) {
            String branchName = record.Dropoff_Location__r == null ? 'your home branch' : record.Dropoff_Location__r.Name;
            body += 'These items include Hazmat products (such as aerosols) and cannot be shipped. '
                    + 'Please bring them to ' + branchName + ' by ' + dropoffBy.format()
                    + ' and quote RMA ' + record.ERP_RMA_Number__c + '. Drop-off is only available at your home branch.';
        } else if (String.isNotBlank(record.Carrier_Label_URL__c)) {
            body += 'Print your prepaid return label here: ' + record.Carrier_Label_URL__c + '\n'
                    + 'Write RMA ' + record.ERP_RMA_Number__c + ' on the box and hand it to the carrier.';
        } else {
            body += 'Your prepaid return label will follow in a separate email. '
                    + 'Please write RMA ' + record.ERP_RMA_Number__c + ' on the box.';
        }
        return body;
    }

    private static String itemList(ReturnOrder record) {
        List<String> lines = new List<String>();
        for (ReturnOrderLineItem item : record.ReturnOrderLineItems) {
            if (item.Type != null && item.Type != 'Order Product') {
                continue;
            }
            String name = item.Product2 == null ? 'Item' : item.Product2.Name;
            String qty = item.QuantityReturned == null ? '0' : item.QuantityReturned.stripTrailingZeros().toPlainString();
            lines.add('- ' + name + ' x ' + qty);
        }
        return String.join(lines, '\n');
    }

    private static Id branchQueueId() {
        String queueName = RmaSettings.get().Branch_Queue__c;
        if (String.isBlank(queueName)) {
            return null;
        }
        List<Group> queues = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :queueName LIMIT 1];
        return queues.isEmpty() ? null : queues[0].Id;
    }

    @TestVisible
    private static Date addBusinessDays(Date start, Integer days) {
        Date result = start;
        Integer added = 0;
        while (added < days) {
            result = result.addDays(1);
            // toStartOfWeek is locale-dependent, so compare day names via a Datetime.
            String dayName = Datetime.newInstance(result, Time.newInstance(12, 0, 0, 0)).format('E');
            if (dayName != 'Sat' && dayName != 'Sun') {
                added++;
            }
        }
        return result;
    }
}
