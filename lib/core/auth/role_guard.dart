import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'app_role.dart';
import 'auth_session.dart';

/// Shows [child] only when the signed-in user has [permission]. Wrap every
/// protected screen with it at the place the screen is opened.
class RoleGuard extends StatelessWidget {
  final AppPermission permission;
  final Widget child;

  const RoleGuard({super.key, required this.permission, required this.child});

  @override
  Widget build(BuildContext context) {
    return AuthSession.can(permission) ? child : const AccessDeniedScreen();
  }
}

class AccessDeniedScreen extends StatelessWidget {
  const AccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(title: const Text('Access Denied')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 56, color: AppTheme.primary),
              const SizedBox(height: 14),
              const Text(
                'You do not have permission to open this page.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
