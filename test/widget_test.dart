import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gold_shop_app/app/app.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('Gold Shop app loads', (WidgetTester tester) async {
    await tester.pumpWidget(const GoldShopApp());
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Login'), findsWidgets);
  });
}
