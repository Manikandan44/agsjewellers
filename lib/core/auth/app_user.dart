import 'app_role.dart';

class AppUser {
  final int id;
  final String username;
  final String displayName;
  final AppRole role;
  final bool isActive;
  final DateTime? lastLoginAt;

  const AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
    required this.isActive,
    this.lastLoginAt,
  });

  /// Returns null when the stored role is not one this app knows, so such a
  /// row can never get any access.
  static AppUser? fromRow(Map<String, Object?> row) {
    final role = AppRole.fromId(row['role'] as String?);
    if (role == null) return null;
    return AppUser(
      id: row['id'] as int,
      username: '${row['username']}',
      displayName: '${row['display_name']}',
      role: role,
      isActive: (row['is_active'] as int? ?? 0) == 1,
      lastLoginAt: DateTime.tryParse('${row['last_login_at'] ?? ''}'),
    );
  }
}
