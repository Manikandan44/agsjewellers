import 'package:flutter/foundation.dart';

import 'app_role.dart';
import 'app_user.dart';
import 'auth_session.dart';
import 'password_hasher.dart';
import 'user_repository.dart';

class AuthResult {
  final bool ok;
  final String message;

  const AuthResult.success()
      : ok = true,
        message = '';

  const AuthResult.failure(this.message) : ok = false;
}

class _Attempts {
  int failures = 0;
  DateTime? lockedUntil;
}

/// Sign in / sign out and user management rules.
class AuthService {
  AuthService._();

  static const int _maxFailures = 5;
  static const Duration _lockTime = Duration(seconds: 30);
  static final Map<String, _Attempts> _attempts = {};

  // ---------------------------------------------------------------- checks

  static String? validateUsername(String? value) {
    final text = (value ?? '').trim();
    if (text.length < 3) return 'Username must be at least 3 characters';
    if (text.length > 30) return 'Username can be at most 30 characters';
    if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(text)) {
      return 'Use letters, numbers, dot, dash or underscore only';
    }
    return null;
  }

  static String? validatePassword(String? value) {
    if ((value ?? '').length < 6) return 'Password must be at least 6 characters';
    return null;
  }

  static String? validateName(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter a name';
    return null;
  }

  // ----------------------------------------------------------- first launch

  /// True until the owner has created the first (Super Admin) account.
  static Future<bool> needsSetup() async => (await UserRepository.countUsers()) == 0;

  /// Creates the first Super Admin with the owner's own username and
  /// password. Fails if any user already exists.
  static Future<AuthResult> createFirstSuperAdmin({
    required String displayName,
    required String username,
    required String password,
  }) async {
    final error = validateName(displayName) ??
        validateUsername(username) ??
        validatePassword(password);
    if (error != null) return AuthResult.failure(error);

    try {
      final salt = PasswordHasher.newSalt();
      final id = await UserRepository.insertFirstSuperAdmin(
        await _newUserRow(
          displayName: displayName,
          username: username,
          role: AppRole.superAdmin,
          password: password,
          salt: salt,
        ),
      );
      if (id == null) {
        return const AuthResult.failure('Setup is already done. Please sign in.');
      }
      // Sign in straight away from the new row; checking the password again
      // would repeat the slow hashing.
      final user = await UserRepository.findById(id);
      if (user == null) {
        return const AuthResult.failure('Account created. Please sign in.');
      }
      await UserRepository.touchLastLogin(user.id);
      AuthSession.start(user);
      return const AuthResult.success();
    } catch (e) {
      debugPrint('FIRST SUPER ADMIN ERROR: $e');
      return AuthResult.failure('Could not create the account: $e');
    }
  }

  // ------------------------------------------------------------ sign in/out

  static Future<AuthResult> login(String username, String password) async {
    final name = username.trim();
    final key = name.toLowerCase();
    final attempts = _attempts.putIfAbsent(key, _Attempts.new);

    final lockedUntil = attempts.lockedUntil;
    if (lockedUntil != null && DateTime.now().isBefore(lockedUntil)) {
      final seconds = lockedUntil.difference(DateTime.now()).inSeconds + 1;
      return AuthResult.failure(
        'Too many wrong attempts. Try again in $seconds seconds.',
      );
    }

    try {
      final row = await UserRepository.findCredentials(name);
      var passwordOk = false;
      if (row != null) {
        passwordOk = await PasswordHasher.verifyAsync(
          password,
          salt: '${row['salt']}',
          expectedHash: '${row['password_hash']}',
          rounds: (row['iterations'] as int?) ?? PasswordHasher.defaultRounds,
        );
      } else {
        // Same work for unknown names, so timing does not reveal them.
        await PasswordHasher.hashAsync(password, PasswordHasher.newSalt());
      }

      final user = row == null ? null : AppUser.fromRow(row);

      // An inactive account (or one with an unknown role) gets exactly the
      // same answer as a username that does not exist.
      if (!passwordOk || user == null || !user.isActive) {
        attempts.failures++;
        if (attempts.failures >= _maxFailures) {
          attempts.failures = 0;
          attempts.lockedUntil = DateTime.now().add(_lockTime);
        }
        return const AuthResult.failure('Invalid username or password.');
      }

      attempts.failures = 0;
      attempts.lockedUntil = null;
      await UserRepository.touchLastLogin(user.id);
      AuthSession.start(user);
      return const AuthResult.success();
    } catch (e) {
      debugPrint('LOGIN ERROR: $e');
      return AuthResult.failure('Could not sign in: $e');
    }
  }

  /// Ends the session only. No data is deleted.
  static void logout() => AuthSession.end();

  // -------------------------------------------------------- user management

  static Future<List<AppUser>> listUsers() {
    AuthSession.require(AppPermission.userManagement);
    return UserRepository.listUsers();
  }

  /// Returns an error message, or null when the user was created.
  static Future<String?> createUser({
    required String displayName,
    required String username,
    required AppRole role,
    required String password,
  }) async {
    AuthSession.require(AppPermission.userManagement);
    final error = validateName(displayName) ??
        validateUsername(username) ??
        validatePassword(password);
    if (error != null) return error;

    try {
      if (await UserRepository.findCredentials(username.trim()) != null) {
        return 'That username is already taken';
      }
      await UserRepository.insertUser(
        await _newUserRow(
          displayName: displayName,
          username: username,
          role: role,
          password: password,
          salt: PasswordHasher.newSalt(),
          createdBy: AuthSession.user?.id,
        ),
      );
      return null;
    } catch (e) {
      debugPrint('CREATE USER ERROR: $e');
      return 'Could not create the user: $e';
    }
  }

  /// Returns an error message, or null when saved. A blank [newPassword]
  /// keeps the current password.
  static Future<String?> updateUser({
    required int id,
    required String displayName,
    required AppRole role,
    required bool isActive,
    String newPassword = '',
  }) async {
    AuthSession.require(AppPermission.userManagement);
    final error = validateName(displayName) ??
        (newPassword.isEmpty ? null : validatePassword(newPassword));
    if (error != null) return error;

    try {
      final target = await UserRepository.findById(id);
      if (target == null) return 'User not found';

      final self = AuthSession.user?.id == id;
      if (self && (!isActive || role != target.role)) {
        return 'You cannot change your own role or disable your own account';
      }
      // Someone who can manage users must always stay active, otherwise
      // nobody could bring the other accounts back.
      final losesUserManager = target.role.managesUsers &&
          target.isActive &&
          (!role.managesUsers || !isActive);
      if (losesUserManager &&
          await UserRepository.countActiveUserManagers(excludingId: id) == 0) {
        return 'At least one active Super Admin or Special Admin must remain';
      }

      final values = <String, Object?>{
        'display_name': displayName.trim(),
        'role': role.id,
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (newPassword.isNotEmpty) {
        final salt = PasswordHasher.newSalt();
        values['salt'] = salt;
        values['iterations'] = PasswordHasher.defaultRounds;
        values['password_hash'] = await PasswordHasher.hashAsync(newPassword, salt);
      }
      await UserRepository.updateUser(id, values);
      return null;
    } catch (e) {
      debugPrint('UPDATE USER ERROR: $e');
      return 'Could not save the user: $e';
    }
  }

  /// Switches an account between Active and Inactive. An inactive user cannot
  /// sign in; nothing is deleted. Returns an error message, or null when done.
  static Future<String?> setUserActive(AppUser user, bool active) {
    return updateUser(
      id: user.id,
      displayName: user.displayName,
      role: user.role,
      isActive: active,
    );
  }

  // ---------------------------------------------------------------- helpers

  static Future<Map<String, Object?>> _newUserRow({
    required String displayName,
    required String username,
    required AppRole role,
    required String password,
    required String salt,
    int? createdBy,
  }) async {
    final now = DateTime.now().toIso8601String();
    return {
      'username': username.trim(),
      'display_name': displayName.trim(),
      'role': role.id,
      'password_hash': await PasswordHasher.hashAsync(password, salt),
      'salt': salt,
      'iterations': PasswordHasher.defaultRounds,
      'is_active': 1,
      'created_at': now,
      'updated_at': now,
      'created_by': createdBy,
    };
  }
}
