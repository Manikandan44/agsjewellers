// Direct thermal printing (Bluetooth / USB / WiFi).
//
// Chrome (web) cannot talk to these printers through this plugin, so the web
// build gets a small stub and only the phone / Windows build gets the real
// implementation. This keeps `flutter run -d chrome` compiling.
export 'thermal_direct_stub.dart'
    if (dart.library.io) 'thermal_direct_io.dart';
