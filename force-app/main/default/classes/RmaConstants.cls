/**
 * @description         : SS2-3. Shared picklist values for the RMA submission.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class RmaConstants {
    public static final String STATUS_REQUESTED = 'Requested';
    public static final String STATUS_PENDING = 'Pending';
    public static final String STATUS_SUCCEEDED = 'Succeeded';
    public static final String STATUS_FAILED = 'Failed';

    public static final String METHOD_CARRIER = 'Carrier Label';
    public static final String METHOD_BRANCH = 'Branch Drop-off';
}
