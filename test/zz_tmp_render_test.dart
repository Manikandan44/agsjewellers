// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/app_user.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/features/billing/bill_pdf_screen.dart';
import 'package:gold_shop_app/features/billing/bill_utils.dart';

const out = r'C:\Users\Dell\AppData\Local\Temp\claude\d--Billing-gold-shop-app\886ad5dd-159e-446d-8497-be82113393fc\scratchpad';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render', () async {
    final row = buildBillRow(customerName: 'Ramesh Kumar', mobile: '9876543210', itemName: 'Gold Necklace', purity: '22K - KDM-916', goldRate: 14000.5, grossWeight: 52.44, stoneWeight: .5, netGoldWeight: 51.94, goldValue: 727185.97, wastagePercentage: 8, wastageValue: 58174.88, makingCharges: 25970, discount: 1000, gstValue: 24309.92);
    final bytes = await buildBillPdf({...row, 'id': 5, 'estimation_id': 12, 'location': 'Dindigul', 'created_at': '2026-10-31T10:00:00'});
    File('$out\\bill_gst.pdf').writeAsBytesSync(bytes);
    final plain = buildBillRow(customerName: 'மணிகண்டன்', mobile: '', itemName: 'Gold Ring', purity: '18K', goldRate: 9000, grossWeight: 5, stoneWeight: 0, netGoldWeight: 5, goldValue: 45000, wastagePercentage: 0, wastageValue: 0, makingCharges: 0, discount: 0, gstValue: 0);
    File('$out\\bill_nogst.pdf').writeAsBytesSync(await buildBillPdf({...plain, 'id': 6, 'estimation_id': 13, 'created_at': '2026-10-31T10:00:00'}));
  });

  test('migration v2 to v3 and upsert', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AuthSession.start(AppUser(
      id: 1,
      username: 'super',
      displayName: 'Super Admin',
      role: AppRole.superAdmin,
      isActive: true,
    ));
    final path = p.join(await getDatabasesPath(), 'ags_jewellers.db');
    await deleteDatabase(path);
    final old = await openDatabase(path, version: 2, onCreate: (db, _) async {
      await db.execute('CREATE TABLE customers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, location TEXT NOT NULL, mobile TEXT NOT NULL, idProofType TEXT, idProof TEXT, dob TEXT, anniversary TEXT, updatedAt TEXT)');
      await db.execute('CREATE TABLE estimations (id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER, final_total REAL)');
      await db.insert('customers', {'name': 'A', 'location': 'Palani', 'mobile': '1'});
      await db.insert('estimations', {'customer_id': 1, 'final_total': 5});
    });
    await old.close();

    Map<String, dynamic> r(double gold) => buildBillRow(customerName: 'A', mobile: '1', itemName: 'Gold Ring', purity: '18K', goldRate: 1, grossWeight: 1, stoneWeight: 0, netGoldWeight: 1, goldValue: gold, wastagePercentage: 0, wastageValue: 0, makingCharges: 0, discount: 0, gstValue: 0);
    final first = await AgsLocalStorage.saveBill(1, r(100));
    final second = await AgsLocalStorage.saveBill(1, r(200));
    expect(first['location'], 'Palani');
    expect(second['id'], first['id']);
    expect(second['created_at'], first['created_at']);
    expect(second['total'], 200);
    expect((await AgsLocalStorage.getBills()).length, 1);
    expect((await AgsLocalStorage.getEstimations()).length, 1);
    await (await AgsLocalStorage.database).close();
    await deleteDatabase(path);
  });
}
