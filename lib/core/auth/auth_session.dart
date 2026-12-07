import 'package:flutter/foundation.dart';

import 'app_role.dart';
import 'app_user.dart';
import 'user_grants.dart';

/// Thrown by the data layer when the signed-in user is not allowed to do
/// something, even if a screen somehow let the request through.
class PermissionDeniedException implements Exception {
  final AppPermission? permission;

  const PermissionDeniedException([this.permission]);

  @override
  String toString() => 'You do not have permission for this action.';
}

/// Who is signed in right now. Kept in memory only: closing the app signs the
/// user out, and signing out never touches the database.
class AuthSession {
  AuthSession._();

  static AppUser? _user;

  static AppUser? get user => _user;

  static bool get isSignedIn => _user != null;

  static Set<AppPermission> _grants = {};

  /// Bumps when the switched-on screens of the signed-in user change.
  static final ValueNotifier<int> grantsChanged = ValueNotifier<int>(0);

  static void start(AppUser user) {
    _user = user;
    _grants = {};
    loadGrants();
  }

  static void end() {
    _user = null;
    _grants = {};
  }

  /// Reads the screens the Super Admin switched on for this user.
  static Future<void> loadGrants() async {
    final current = _user;
    if (current == null) return;
    final loaded = await UserGrants.load(current.id);
    if (_user?.id != current.id) return;
    _grants = loaded;
    grantsChanged.value++;
  }

  static bool can(AppPermission permission) {
    final current = _user;
    if (current == null || !current.isActive) return false;
    // These two are off for everybody until the Super Admin switches them on.
    if (UserGrants.grantable.contains(permission)) {
      return _grants.contains(permission);
    }
    return current.role.can(permission);
  }

  /// True when the user has at least one of [permissions].
  static bool canAny(List<AppPermission> permissions) => permissions.any(can);

  static void requireAny(List<AppPermission> permissions) {
    if (!canAny(permissions)) {
      throw PermissionDeniedException(permissions.first);
    }
  }

  /// Use at the start of any operation that must be protected.
  static void require(AppPermission permission) {
    if (!can(permission)) throw PermissionDeniedException(permission);
  }

  /// True when the signed-in user may only work with GST estimations.
  static bool get gstEstimationsOnly => _user?.role.seesGstEstimationsOnly ?? false;

  /// Creating a bill: Admin and Super Admin can make either type, GST Admin
  /// only GST bills.
  static bool canCreateBillType(String? type) =>
      can(AppPermission.createBills) || can(BillType.permissionFor(type));

  /// A bill may be opened by whoever can see its type, and by anyone who can
  /// create bills (so a worker can print the bill they just made).
  static bool canOpenBill(Map<String, dynamic> bill) =>
      canViewBill(bill) || can(AppPermission.createBills);

  static bool canViewBillType(String? type) =>
      can(BillType.permissionFor(type));

  static bool canViewBill(Map<String, dynamic> bill) =>
      canViewBillType(bill['bill_type'] as String?);
}
