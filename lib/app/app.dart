import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/presentation/screens/login_screen.dart';
import '../features/sync/sync_connection_watch.dart';

class GoldShopApp extends StatelessWidget {
  const GoldShopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AGS Jewellers',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      navigatorKey: appNavigatorKey,
      builder: (context, child) =>
          SyncConnectionWatch(child: child ?? const SizedBox.shrink()),
      home: const LoginScreen(),
    );
  }
}
