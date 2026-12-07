import 'package:flutter/material.dart';

import 'app/app.dart';
import 'core/network/sync_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Reads the Wi-Fi sync mode (Main / Other phone) before anything uses the
  // database.
  await SyncController.init();
  runApp(const GoldShopApp());
}
