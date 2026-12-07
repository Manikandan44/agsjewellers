import 'package:flutter/material.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../dashboard/presentation/screens/dashboard_screen.dart';
import '../../../sync/sync_settings_screen.dart';

/// Shown only once, before any account exists. The owner chooses the Super
/// Admin username and password, so no default password is ever shipped.
class FirstRunSetupScreen extends StatefulWidget {
  const FirstRunSetupScreen({super.key});

  @override
  State<FirstRunSetupScreen> createState() => _FirstRunSetupScreenState();
}

class _FirstRunSetupScreenState extends State<FirstRunSetupScreen> {
  static const Color _maroon = Color(0xFF4A0908);
  static const Color _deepMaroon = Color(0xFF260403);
  static const Color _gold = Color(0xFFE8B83F);
  static const Color _ivory = Color(0xFFFFF7E8);

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _hide = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    // Let the button show "Creating..." before the password hashing starts.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final result = await AuthService.createFirstSuperAdmin(
      displayName: _name.text,
      username: _username.text,
      password: _password.text,
    );
    if (!mounted) return;

    if (result.ok) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
      );
    } else {
      setState(() {
        _saving = false;
        _error = result.message;
      });
    }
  }

  // Same look as the login screen: a placeholder that disappears while typing.
  InputDecoration _decoration(String hint, IconData icon, {Widget? suffix}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF8A7163), fontSize: 14),
      prefixIcon: Icon(icon, color: _maroon),
      suffixIcon: suffix,
      filled: true,
      fillColor: _ivory,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _gold),
      ),
    );
  }

  // Shows / hides both password boxes together.
  Widget _eyeButton() {
    return IconButton(
      tooltip: _hide ? 'Show password' : 'Hide password',
      onPressed: () => setState(() => _hide = !_hide),
      icon: Icon(
        _hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        color: _maroon,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _maroon,
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'wifi-sync',
        tooltip: 'Wi-Fi Sync (2 phones)',
        backgroundColor: _gold,
        foregroundColor: _maroon,
        onPressed: () => SyncSettingsScreen.open(context),
        child: const Icon(Icons.wifi_tethering),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: _deepMaroon,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _gold.withValues(alpha: .7)),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'First-time setup',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _gold, fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Create the Super Admin account for this phone. '
                        'Keep the password safe: it cannot be recovered.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _ivory, fontSize: 13),
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        decoration: _decoration('Owner name', Icons.badge_outlined),
                        validator: AuthService.validateName,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        decoration: _decoration('Username', Icons.person_outline),
                        validator: AuthService.validateUsername,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _hide,
                        textInputAction: TextInputAction.next,
                        decoration: _decoration(
                          'Password',
                          Icons.lock_outline,
                          suffix: _eyeButton(),
                        ),
                        validator: AuthService.validatePassword,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirm,
                        obscureText: _hide,
                        onFieldSubmitted: (_) => _create(),
                        decoration: _decoration(
                          'Confirm password',
                          Icons.lock_reset_outlined,
                          suffix: _eyeButton(),
                        ),
                        validator: (value) =>
                            value == _password.text ? null : 'Passwords do not match',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFFFB4AB)),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _saving ? null : _create,
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _deepMaroon,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        child: Text(_saving ? 'Creating...' : 'Create Super Admin'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
