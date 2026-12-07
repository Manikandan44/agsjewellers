import 'package:flutter/material.dart';


import '../../../../core/auth/auth_service.dart';
import '../../../dashboard/presentation/screens/dashboard_screen.dart';
import '../../../sync/sync_settings_screen.dart';
import 'first_run_setup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _hidePassword = true;
  bool _rememberMe = false;
  bool _loading = false;

  static const Color _maroon = Color(0xFF4A0908);
  static const Color _deepMaroon = Color(0xFF260403);
  static const Color _gold = Color(0xFFE8B83F);
  static const Color _ivory = Color(0xFFFFF7E8);

  @override
  void initState() {
    super.initState();
    _checkFirstRun();
  }

  // On a fresh install there is no account yet: the owner creates the
  // Super Admin first.
  Future<void> _checkFirstRun() async {
    try {
      if (await AuthService.needsSetup() && mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const FirstRunSetupScreen()),
        );
      }
    } catch (e) {
      debugPrint('FIRST RUN CHECK ERROR: $e');
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _loading = true);
    // Let the loading state draw before the password check starts.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final result = await AuthService.login(
      _usernameController.text,
      _passwordController.text,
    );

    if (!mounted) return;

    if (result.ok) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const DashboardScreen()),
      );
      return;
    }

    setState(() => _loading = false);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _deepMaroon,
        title: const Text(
          'Login Failed',
          style: TextStyle(color: _gold, fontWeight: FontWeight.bold),
        ),
        content: Text(
          result.message,
          style: const TextStyle(color: _ivory),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: _deepMaroon,
            ),
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  InputDecoration _field(
    String hint,
    IconData icon, {
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: _maroon),
      suffixIcon: suffix,
      filled: true,
      fillColor: _ivory,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 17,
      ),
      hintStyle: const TextStyle(
        color: Color(0xFF8A7163),
        fontSize: 14,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _gold, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD7A642), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _gold, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFBA1A1A)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: Color(0xFFBA1A1A),
          width: 1.5,
        ),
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            final desktop = constraints.maxWidth >= 900;
            final horizontalPadding = desktop ? 24.0 : 16.0;

            return SingleChildScrollView(
              padding: EdgeInsets.all(horizontalPadding),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1450),
                  child: desktop
                      ? SizedBox(
                          height: constraints.maxHeight -
                              (horizontalPadding * 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 6,
                                child: _brandPanel(compact: false),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                flex: 4,
                                child: Center(child: _loginCard()),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _brandPanel(compact: true),
                            const SizedBox(height: 18),
                            _loginCard(),
                            const SizedBox(height: 8),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _brandPanel({required bool compact}) {
    return Container(
      width: double.infinity,
      height: compact ? 340 : double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _deepMaroon,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _gold, width: 1.6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // IMPORTANT: this asset must exist at this exact path in pubspec.yaml.
          // The JPG path is used here because the project previously used this name.
          Image.asset(
            'assets/images/ags_login_brand_panel.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (context, error, stackTrace) {
              return _brandFallback();
            },
          ),
          // Subtle maroon tint helps the panel remain consistent with AGS branding.
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  _deepMaroon.withValues(alpha: 0.10),
                  Colors.transparent,
                  _deepMaroon.withValues(alpha: 0.08),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandFallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF260403), Color(0xFF5A0C0A), Color(0xFF310605)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -70,
            right: -65,
            child: _goldRing(220),
          ),
          Positioned(
            bottom: -95,
            left: -65,
            child: _goldRing(210),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _goldLogoMark(),
                const SizedBox(height: 10),
                const Text(
                  'AGS',
                  style: TextStyle(
                    color: _gold,
                    fontSize: 48,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 8,
                  ),
                ),
                const Text(
                  'JEWELLERS',
                  style: TextStyle(
                    color: Color(0xFFFFE5A0),
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Gold   |   Purity   |   Trust',
                  style: TextStyle(
                    color: _ivory,
                    fontSize: 15,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 22),
                const Divider(color: _gold, thickness: 0.8),
                const SizedBox(height: 18),
                const Text(
                  'Your Trusted',
                  style: TextStyle(
                    color: _ivory,
                    fontSize: 24,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const Text(
                  'Jewellery Partner',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _gold,
                    fontSize: 27,
                    fontWeight: FontWeight.bold,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const Spacer(),
                const Row(
                  children: [
                    Expanded(child: _BrandFeature(
                      icon: Icons.diamond_outlined,
                      title: 'Premium',
                      subtitle: 'Collections',
                    )),
                    _GoldDivider(),
                    Expanded(child: _BrandFeature(
                      icon: Icons.verified_outlined,
                      title: '100%',
                      subtitle: 'Hallmarked',
                    )),
                    _GoldDivider(),
                    Expanded(child: _BrandFeature(
                      icon: Icons.groups_rounded,
                      title: 'Trusted',
                      subtitle: 'by Generations',
                    )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _goldRing(double size) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: _gold.withValues(alpha: 0.13),
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _goldLogoMark() {
    return SizedBox(
      width: 100,
      height: 100,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _gold, width: 2),
            ),
          ),
          const Icon(
            Icons.spa_rounded,
            size: 70,
            color: _gold,
          ),
          const Positioned(
            bottom: 17,
            child: Text(
              'AGS',
              style: TextStyle(
                color: _deepMaroon,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginCard() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _gold, width: 1.5),
          color: _ivory,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 5,
                decoration: BoxDecoration(
                  color: _gold,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Welcome Back',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF641B17),
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Sign in to manage your jewellery business',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF8B6250),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 28),
              TextFormField(
                controller: _usernameController,
                textInputAction: TextInputAction.next,
                style: const TextStyle(
                  color: _maroon,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _field('Username', Icons.person_outline_rounded),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter username';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                obscureText: _hidePassword,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _login(),
                style: const TextStyle(
                  color: _maroon,
                  fontWeight: FontWeight.w600,
                ),
                decoration: _field(
                  'Password',
                  Icons.lock_outline_rounded,
                  suffix: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: () {
                      setState(() => _hidePassword = !_hidePassword);
                    },
                    icon: Icon(
                      _hidePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: _maroon,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter password';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: Checkbox(
                      value: _rememberMe,
                      activeColor: _maroon,
                      checkColor: _gold,
                      side: const BorderSide(color: _gold),
                      onChanged: (value) {
                        setState(() => _rememberMe = value ?? false);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Remember me',
                      style: TextStyle(
                        color: Color(0xFF641B17),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please contact your administrator to reset your password.',
                          ),
                        ),
                      );
                    },
                    child: const Text(
                      'Forgot Password?',
                      style: TextStyle(
                        color: _maroon,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 58,
                child: FilledButton(
                  onPressed: _loading ? null : _login,
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: _maroon,
                    disabledBackgroundColor: _gold.withValues(alpha: 0.6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(
                        color: Color(0xFFFFE7A0),
                        width: 1.2,
                      ),
                    ),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: _maroon,
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.arrow_forward_rounded, size: 22),
                            SizedBox(width: 12),
                            Text(
                              'Login',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandFeature extends StatelessWidget {
  const _BrandFeature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFFE8B83F), size: 30),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFE8B83F),
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFFFF7E8),
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _GoldDivider extends StatelessWidget {
  const _GoldDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: const Color(0x80E8B83F),
    );
  }
}
