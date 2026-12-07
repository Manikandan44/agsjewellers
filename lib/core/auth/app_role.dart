/// Everything a user can be allowed to open or do in the app.
enum AppPermission {
  estimation,
  gstBilling,
  nonGstBilling,
  // Create a bill from an estimation (either type) without seeing the
  // Billing list. This is what shop workers (Admin) get.
  createBills,
  inwardOutward,
  reports,
  userManagement,
  settings,
  // Item Master and barcode loop-tag printing.
  stock,
  // Owner-only stock work: opening stock, inward, purchase, adjustment, reports.
  stockManagement,
  // Switched on per user by the Super Admin (User Management > Edit User).
  purchaseManagement,
  purchaseInward,
  manualInward,
  stockReports,
  // Scan / pick stock items while making estimations and bills.
  stockScan,
  // Print barcode tags.
  tagPrint,
  // Outward for sample / repair only (Admin), recorded with the user.
  sampleOutward,
  // Correct saved estimations and bills (owner only). Every change is logged.
  corrections,
  // Export / import of report data (owner only).
  dataTransfer,
}

/// The three kinds of account. The permission list of each role lives here,
/// in one place, so it is easy to review and change.
enum AppRole {
  superAdmin('super_admin', 'Super Admin'),
  admin('admin', 'Admin'),
  gstAdmin('gst_admin', 'GST Admin'),
  specialAdmin('special_admin', 'Special Admin');

  const AppRole(this.id, this.label);

  /// Value stored in the database.
  final String id;

  /// Name shown on screen.
  final String label;

  static AppRole? fromId(String? id) {
    for (final role in values) {
      if (role.id == id) return role;
    }
    return null;
  }

  Set<AppPermission> get permissions {
    switch (this) {
      case AppRole.superAdmin:
        return AppPermission.values.toSet();
      case AppRole.admin:
        // Admin makes estimations and bills, but has no Billing list or
        // reports. Super Admin and GST Admin look at the bills.
        return const {
          AppPermission.estimation,
          AppPermission.createBills,
          AppPermission.stock,
          AppPermission.stockScan,
          AppPermission.tagPrint,
          AppPermission.sampleOutward,
        };
      case AppRole.gstAdmin:
        // Estimation is limited to GST estimations (see seesGstEstimationsOnly).
        return const {
          AppPermission.estimation,
          AppPermission.gstBilling,
          AppPermission.stockScan,
        };
      case AppRole.specialAdmin:
        // Account recovery only: manages users, sees no business data.
        return const {AppPermission.userManagement};
    }
  }

  bool can(AppPermission permission) => permissions.contains(permission);

  /// Roles that can manage other users (Super Admin and Special Admin).
  bool get managesUsers => can(AppPermission.userManagement);

  /// GST Admin works only with estimations that have GST. Estimations with
  /// "No GST" stay with Admin and Super Admin.
  bool get seesGstEstimationsOnly => this == AppRole.gstAdmin;
}

/// Bill kinds stored in `bills.bill_type`.
class BillType {
  BillType._();

  static const String gst = 'GST';
  static const String nonGst = 'NON_GST';
  static const List<String> all = [gst, nonGst];

  /// The permission needed to see or create a bill of this type. Anything
  /// that is not clearly a GST bill needs the stricter Non-GST permission.
  static AppPermission permissionFor(String? type) =>
      type == gst ? AppPermission.gstBilling : AppPermission.nonGstBilling;

  static String label(String? type) => type == gst ? 'GST' : 'Non-GST';
}
