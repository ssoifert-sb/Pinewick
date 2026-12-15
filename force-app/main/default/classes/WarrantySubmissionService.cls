/**
 * @description         : SS2-8. Manufacturer warranty submissions from the SS2-6 warranty Case, with no re-typing:
 *                        - Warranty_Manufacturer__mdt says how a manufacturer takes claims: CSV Email (the agreed
 *                          three) or Staff Managed (everyone else). No portal integrations.
 *                        - check(): what is missing before sending (configured required fields, evidence).
 *                        - buildCsv(): header + one row from the configured Case field paths.
 *                        - send(): CSV Email emails the CSV and the claim's files; Staff Managed only marks it sent.
 *                        - recordDecision(): Repair / Replace / Deny with notes.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class WarrantySubmissionService {
    public static final String CSV_EMAIL = 'CSV Email';
    public static final String STAFF_MANAGED = 'Staff Managed';
    public static final String SUBMITTED = 'Submitted';
    public static final String SENT = 'Sent to Manufacturer';
    public static final String DECISION_RECORDED = 'Decision Recorded';
    private static final Pattern FIELD_PATH = Pattern.compile('^[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)?$');

    @TestVisible
    private static Map<String, Warranty_Manufacturer__mdt> testConfigs;

    /**
     * @description One CSV column.
     */
    public class Column {
        public String header;
        public String path;
    }

    /**
     * @description What the staff tool shows.
     */
    public class SubmissionState {
        @AuraEnabled public String manufacturer;
        @AuraEnabled public String method;
        @AuraEnabled public String submissionEmail;
        @AuraEnabled public String acknowledgementNotes;
        @AuraEnabled public String status;
        @AuraEnabled public String decision;
        @AuraEnabled public Datetime sentAt;
        @AuraEnabled public Integer evidenceCount;
        @AuraEnabled public List<String> missing = new List<String>();
        @AuraEnabled public Boolean canSend = false;
    }

    /**
     * @description The active configuration for a manufacturer, or a Staff Managed stand-in.
     * @param developerName Case.Warranty_Manufacturer__c
     * @return configuration (never null)
     */
    public static Warranty_Manufacturer__mdt configFor(String developerName) {
        Warranty_Manufacturer__mdt config;
        if (String.isNotBlank(developerName)) {
            config = testConfigs != null ? testConfigs.get(developerName) : Warranty_Manufacturer__mdt.getInstance(developerName);
        }
        if (config == null || config.Active__c != true) {
            config = new Warranty_Manufacturer__mdt(Submission_Method__c = STAFF_MANAGED, Active__c = true);
        }
        return config;
    }

    /**
     * @description Display name for a manufacturer configuration.
     * @param config the configuration
     * @param developerName Case.Warranty_Manufacturer__c
     * @return name
     */
    public static String labelFor(Warranty_Manufacturer__mdt config, String developerName) {
        if (config.MasterLabel != null) {
            return config.MasterLabel;
        }
        return String.isBlank(developerName) ? 'Not set (staff managed)' : developerName + ' (staff managed)';
    }

    /**
     * @description Parses "Header=Field.Path, Field" into columns. Rejects anything that is not a field path.
     * @param spec CSV_Columns__c
     * @return columns
     */
    public static List<Column> parseColumns(String spec) {
        List<Column> columns = new List<Column>();
        if (String.isBlank(spec)) {
            return columns;
        }
        for (String part : spec.split(',')) {
            if (String.isBlank(part)) {
                continue;
            }
            Column column = new Column();
            column.path = (part.contains('=') ? part.substringAfter('=') : part).trim();
            column.header = (part.contains('=') ? part.substringBefore('=') : column.path).trim();
            if (!FIELD_PATH.matcher(column.path).matches()) {
                throw new SubmissionException('Invalid CSV column field path: ' + column.path);
            }
            columns.add(column);
        }
        return columns;
    }

    /**
     * @description Loads the Case with every field the manufacturer configuration refers to.
     * @param caseId the warranty Case
     * @param config the manufacturer configuration
     * @return Case
     */
    public static Case loadClaim(Id caseId, Warranty_Manufacturer__mdt config) {
        Set<String> paths = new Set<String>{
                'Id', 'CaseNumber', 'Warranty_Manufacturer__c', 'Manufacturer_Submission_Status__c',
                'Manufacturer_Decision__c', 'Sent_To_Manufacturer_At__c'
        };
        for (Column column : parseColumns(config.CSV_Columns__c)) {
            paths.add(column.path);
        }
        for (Column column : parseColumns(config.Required_Fields__c)) {
            paths.add(column.path);
        }
        // Field paths are validated against FIELD_PATH and come from admin-managed custom metadata.
        List<Case> claims = Database.query('SELECT ' + String.join(new List<String>(paths), ', ')
                + ' FROM Case WHERE Id = :caseId');
        if (claims.isEmpty()) {
            throw new SubmissionException('Claim not found.');
        }
        return claims[0];
    }

    /**
     * @description Reads a field path such as Account.Name from a record.
     * @param record the record
     * @param path the field path
     * @return the value, or null
     */
    public static Object valueAt(SObject record, String path) {
        SObject current = record;
        List<String> parts = path.split('\\.');
        for (Integer i = 0; i < parts.size() - 1; i++) {
            current = current == null ? null : current.getSObject(parts[i]);
        }
        return current == null ? null : current.get(parts[parts.size() - 1]);
    }

    /**
     * @description Builds the state for the staff tool, including what is missing before sending.
     * @param caseId the warranty Case
     * @return SubmissionState
     */
    public static SubmissionState state(Id caseId) {
        Case shell = [SELECT Warranty_Manufacturer__c FROM Case WHERE Id = :caseId];
        Warranty_Manufacturer__mdt config = configFor(shell.Warranty_Manufacturer__c);
        Case claim = loadClaim(caseId, config);

        SubmissionState state = new SubmissionState();
        state.manufacturer = labelFor(config, shell.Warranty_Manufacturer__c);
        state.method = config.Submission_Method__c;
        state.submissionEmail = config.Submission_Email__c;
        state.acknowledgementNotes = config.Acknowledgement_Notes__c;
        state.status = claim.Manufacturer_Submission_Status__c;
        state.decision = claim.Manufacturer_Decision__c;
        state.sentAt = claim.Sent_To_Manufacturer_At__c;
        state.evidenceCount = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :caseId];

        for (Column column : parseColumns(config.Required_Fields__c)) {
            Object value = valueAt(claim, column.path);
            if (value == null || String.isBlank(String.valueOf(value))) {
                state.missing.add(column.header);
            }
        }
        if (config.Evidence_Required__c == true && state.evidenceCount == 0) {
            state.missing.add('Evidence file');
        }
        if (config.Submission_Method__c == CSV_EMAIL && String.isBlank(config.Submission_Email__c)) {
            state.missing.add('Manufacturer submission email (configuration)');
        }
        state.canSend = state.missing.isEmpty() && claim.Sent_To_Manufacturer_At__c == null;
        return state;
    }

    /**
     * @description CSV text: one header row and one claim row. Values are quoted; quotes are doubled.
     * @param claim the loaded Case
     * @param columns the columns
     * @return CSV
     */
    public static String buildCsv(Case claim, List<Column> columns) {
        List<String> headers = new List<String>();
        List<String> values = new List<String>();
        for (Column column : columns) {
            headers.add(quote(column.header));
            Object value = valueAt(claim, column.path);
            values.add(quote(value instanceof Date ? ((Date) value).format() : (value == null ? '' : String.valueOf(value))));
        }
        return String.join(headers, ',') + '\r\n' + String.join(values, ',') + '\r\n';
    }

    /**
     * @description Sends (CSV Email) or marks sent (Staff Managed), then records Sent to Manufacturer.
     *              The CSV is saved on the claim as a file either way, as the submission record.
     * @param caseId the warranty Case
     * @return the updated state
     */
    public static SubmissionState send(Id caseId) {
        SubmissionState before = state(caseId);
        if (!before.canSend) {
            throw new SubmissionException(before.sentAt != null
                    ? 'This claim was already sent to the manufacturer.'
                    : 'Complete before sending: ' + String.join(before.missing, ', ') + '.');
        }
        Case shell = [SELECT Warranty_Manufacturer__c FROM Case WHERE Id = :caseId];
        Warranty_Manufacturer__mdt config = configFor(shell.Warranty_Manufacturer__c);
        Case claim = loadClaim(caseId, config);
        List<Column> columns = parseColumns(config.CSV_Columns__c);

        Id csvVersionId;
        if (!columns.isEmpty()) {
            ContentVersion csv = new ContentVersion(
                    Title = 'Warranty claim ' + claim.CaseNumber + ' - ' + labelFor(config, shell.Warranty_Manufacturer__c),
                    PathOnClient = 'warranty-claim-' + claim.CaseNumber + '.csv',
                    VersionData = Blob.valueOf(buildCsv(claim, columns)),
                    FirstPublishLocationId = caseId);
            insert csv;
            csvVersionId = csv.Id;
        }

        if (config.Submission_Method__c == CSV_EMAIL) {
            List<Id> attachments = new List<Id>();
            for (ContentDocumentLink link : [
                    SELECT ContentDocument.LatestPublishedVersionId
                    FROM ContentDocumentLink WHERE LinkedEntityId = :caseId
            ]) {
                attachments.add(link.ContentDocument.LatestPublishedVersionId);
            }
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setToAddresses(new List<String>{ config.Submission_Email__c });
            email.setSubject('Warranty claim ' + claim.CaseNumber);
            email.setPlainTextBody('Please find warranty claim ' + claim.CaseNumber
                    + ' attached as CSV, with the customer\'s supporting evidence.');
            email.setWhatId(caseId);
            email.setSaveAsActivity(true);
            email.setEntityAttachments(attachments);
            Messaging.SendEmailResult result = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ email }, false)[0];
            if (!result.isSuccess()) {
                throw new SubmissionException('The email to the manufacturer failed: ' + result.getErrors()[0].getMessage());
            }
        }

        update new Case(Id = caseId, Manufacturer_Submission_Status__c = SENT, Sent_To_Manufacturer_At__c = Datetime.now());
        return state(caseId);
    }

    /**
     * @description Records the manufacturer decision.
     * @param caseId the warranty Case
     * @param decision Repair, Replace or Deny
     * @param notes required decision notes
     * @return the updated state
     */
    public static SubmissionState recordDecision(Id caseId, String decision, String notes) {
        if (!new Set<String>{ 'Repair', 'Replace', 'Deny' }.contains(decision)) {
            throw new SubmissionException('Choose Repair, Replace or Deny.');
        }
        if (String.isBlank(notes)) {
            throw new SubmissionException('Add decision notes.');
        }
        update new Case(Id = caseId, Manufacturer_Decision__c = decision, Manufacturer_Decision_Notes__c = notes,
                Manufacturer_Submission_Status__c = DECISION_RECORDED, Manufacturer_Decision_At__c = Datetime.now());
        return state(caseId);
    }

    private static String quote(String value) {
        return '"' + (value == null ? '' : value.replace('"', '""')) + '"';
    }

    /**
     * @description A submission problem for staff to fix.
     */
    public class SubmissionException extends Exception {
    }
}
