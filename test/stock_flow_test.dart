// Stock management tests (run on a real SQLite database through FFI).
//
// Needs the dev dependency:  flutter pub add --dev sqflite_common_ffi
// Run with:                  flutter test test/stock_flow_test.dart
//
// The tests use the same repositories and migrations as the app, but a test
// database under .dart_tool, never the real ags_jewellers.db.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/app_user.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/features/billing/bill_utils.dart';
import 'package:gold_shop_app/features/stock/stock_adjustment_repository.dart';
import 'package:gold_shop_app/features/stock/stock_inward_repository.dart';
import 'package:gold_shop_app/features/stock/stock_outward_repository.dart';
import 'package:gold_shop_app/features/stock/stock_report_repository.dart';
import 'package:gold_shop_app/features/stock/stock_repository.dart';

void signInAs(AppRole role) => AuthSession.start(AppUser(
      id: role.index + 1,
      username: role.id,
      displayName: role.label,
      role: role,
      isActive: true,
    ));

Future<int> balanceQty(int itemId) async {
  final db = await AgsLocalStorage.database;
  final rows =
      await db.query('stock_balance', where: 'item_id = ?', whereArgs: [itemId]);
  return rows.isEmpty ? 0 : (rows.first['quantity'] as num).toInt();
}

Future<int> count(String table) async {
  final db = await AgsLocalStorage.database;
  final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM $table');
  return (rows.first['n'] as num).toInt();
}

/// Super Admin creates a 10 g / 1 g stone Chain and returns its id.
Future<int> newItem() async {
  signInAs(AppRole.superAdmin);
  final item = await StockRepository.createItem(
    category: ItemCategory.chain,
    name: 'Test Chain',
    purity: '22K / 916',
    grossWeight: 10,
    stoneWeight: 1,
  );
  return item['id'] as int;
}

Future<void> purchase(int itemId,
    {int qty = 2, String invoice = 'INV-1', double gross = 20, double stone = 2}) {
  signInAs(AppRole.superAdmin);
  return StockInwardRepository.savePurchase(
    supplierName: 'Supplier A',
    supplierInvoiceNo: invoice,
    purchaseDate: DateTime.now(),
    itemId: itemId,
    grossWeight: gross,
    stoneWeight: stone,
    quantity: qty,
  ).then((_) {});
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    signInAs(AppRole.superAdmin);
    final db = await AgsLocalStorage.database;
    for (final t in [
      'stock_ledger', 'stock_balance', 'stock_outward', 'stock_adjustments',
      'purchases', 'tag_print_log', 'item_master', 'item_code_counters',
      'bills', 'estimations',
    ]) {
      await db.delete(t);
    }
  });

  test('1. Only Super Admin creates an item: stock stays unchanged', () async {
    signInAs(AppRole.admin);
    await expectLater(
      StockRepository.createItem(
        category: ItemCategory.ring,
        name: 'Ring',
        purity: '22K / 916',
        grossWeight: 5,
        stoneWeight: 0,
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    signInAs(AppRole.superAdmin);
    final item = await StockRepository.createItem(
      category: ItemCategory.ring,
      name: 'Ring',
      purity: '22K / 916',
      grossWeight: 5,
      stoneWeight: 0,
    );
    expect(item['item_code'], 'AGSGR-0001');
    expect(await count('stock_balance'), 0);
    expect(await count('stock_ledger'), 0);
  });

  test('2. Printing a tag does not change stock', () async {
    final id = await newItem();
    await purchase(id);
    signInAs(AppRole.admin);
    await StockRepository.logTagAction({'id': id, 'item_code': 'AGSGC-0001'}, 'PRINT');
    await StockRepository.logTagAction({'id': id, 'item_code': 'AGSGC-0001'}, 'PRINT');
    expect(await balanceQty(id), 2);
    expect(await count('stock_ledger'), 1);
    signInAs(AppRole.superAdmin);
    final log = await StockRepository.getTagLog();
    expect(log.first['print_count'], 2);
  });

  test('3. Purchase increases stock and writes a ledger entry', () async {
    final id = await newItem();
    await purchase(id, qty: 2);
    expect(await balanceQty(id), 2);
    expect(await count('stock_ledger'), 1);
  });

  test('4. Outward decreases stock', () async {
    final id = await newItem();
    await purchase(id, qty: 2);
    await StockOutwardRepository.saveOutward(
      itemId: id,
      date: DateTime.now(),
      referenceNo: 'OUT-1',
      reason: StockOutwardRepository.reasons.first,
      quantity: 1,
      grossWeight: 10,
      stoneWeight: 1,
    );
    expect(await balanceQty(id), 1);
    expect(await count('stock_ledger'), 2);
  });

  test('5. Adjustment updates balance and ledger', () async {
    final id = await newItem();
    await purchase(id, qty: 2);
    await StockAdjustmentRepository.save(
      itemId: id,
      increase: false,
      quantity: 1,
      grossWeight: 10,
      stoneWeight: 1,
      reason: 'Damaged',
      confirmed: true,
    );
    expect(await balanceQty(id), 1);
    expect(await count('stock_adjustments'), 1);
    expect(await count('stock_ledger'), 2);
    // Reason and confirmation are mandatory.
    await expectLater(
      () => StockAdjustmentRepository.save(
          itemId: id, increase: true, quantity: 1, grossWeight: 1,
          stoneWeight: 0, reason: '', confirmed: true),
      throwsArgumentError,
    );
    await expectLater(
      () => StockAdjustmentRepository.save(
          itemId: id, increase: true, quantity: 1, grossWeight: 1,
          stoneWeight: 0, reason: 'Opening stock', confirmed: false),
      throwsArgumentError,
    );
  });

  test('6. Admin cannot use stock operations', () async {
    final id = await newItem();
    signInAs(AppRole.admin);
    await expectLater(() => StockInwardRepository.findItem('AGSGC-0001'),
        throwsA(isA<PermissionDeniedException>()));
    await expectLater(
      () => StockInwardRepository.savePurchase(
          supplierName: 's', supplierInvoiceNo: 'i', purchaseDate: DateTime.now(),
          itemId: id, grossWeight: 1, stoneWeight: 0, quantity: 1),
      throwsA(isA<PermissionDeniedException>()),
    );
    await expectLater(
      () => StockOutwardRepository.saveOutward(
          itemId: id, date: DateTime.now(), referenceNo: 'x',
          reason: StockOutwardRepository.reasons.first, quantity: 1,
          grossWeight: 1, stoneWeight: 0),
      throwsA(isA<PermissionDeniedException>()),
    );
    await expectLater(() => StockAdjustmentRepository.history(),
        throwsA(isA<PermissionDeniedException>()));
    await expectLater(() => StockReportRepository.currentStock(),
        throwsA(isA<PermissionDeniedException>()));
    await expectLater(
      () => StockRepository.updateItem(
          id: id, name: 'x', purity: '22K / 916', grossWeight: 1,
          stoneWeight: 0, status: 'ACTIVE'),
      throwsA(isA<PermissionDeniedException>()),
    );
  });

  test('7. GST Admin cannot use stock operations', () async {
    signInAs(AppRole.gstAdmin);
    await expectLater(() => StockRepository.getItems(),
        throwsA(isA<PermissionDeniedException>()));
    await expectLater(
      () => StockRepository.createItem(
          category: ItemCategory.chain, name: 'x', purity: '22K / 916',
          grossWeight: 1, stoneWeight: 0),
      throwsA(isA<PermissionDeniedException>()),
    );
    await expectLater(() => StockInwardRepository.getBalances(),
        throwsA(isA<PermissionDeniedException>()));
  });

  test('8. Duplicate inward is rejected', () async {
    final id = await newItem();
    await purchase(id, invoice: 'INV-9');
    await expectLater(purchase(id, invoice: 'INV-9'), throwsArgumentError);
    expect(await balanceQty(id), 2);
  });

  test('9. Duplicate / excess outward is rejected', () async {
    final id = await newItem();
    await purchase(id, qty: 1, gross: 10, stone: 1);
    Future<int> out(String ref, int q) => StockOutwardRepository.saveOutward(
          itemId: id,
          date: DateTime.now(),
          referenceNo: ref,
          reason: StockOutwardRepository.reasons.first,
          quantity: q,
          grossWeight: 10.0 * q,
          stoneWeight: 1.0 * q,
        );
    await expectLater(out('R-0', 2), throwsArgumentError); // more than available
    await out('R-1', 1);
    expect(await balanceQty(id), 0);
    await expectLater(out('R-1', 1), throwsArgumentError); // same reference
    await expectLater(out('R-2', 1), throwsArgumentError); // sold twice
    expect(await balanceQty(id), 0);
  });

  test('10. Bill failure leaves stock unchanged; bill success takes stock',
      () async {
    final id = await newItem();
    final db = await AgsLocalStorage.database;
    Future<int> estimation() => db.insert('estimations', {
          'customer_name': 'Test',
          'item_name': 'Test Chain',
          'final_total': 1000,
          'created_at': DateTime.now().toIso8601String(),
        });
    Map<String, dynamic> row() => buildBillRow(
          customerName: 'Test', mobile: '9', itemName: 'Test Chain',
          purity: '22K / 916', goldRate: 100, grossWeight: 10, stoneWeight: 1,
          netGoldWeight: 9, goldValue: 900, wastagePercentage: 0,
          wastageValue: 0, makingCharges: 100, discount: 0, gstValue: 0,
        );

    // Not purchased yet -> the whole bill must fail.
    final e1 = await estimation();
    await expectLater(
        AgsLocalStorage.saveBill(e1, row(), stockItemId: id), throwsArgumentError);
    expect(await count('bills'), 0);
    expect(await count('stock_outward'), 0);

    // Purchased -> bill and stock outward happen together.
    await purchase(id, qty: 1, gross: 10, stone: 1);
    final bill = await AgsLocalStorage.saveBill(e1, row(), stockItemId: id);
    expect(await count('bills'), 1);
    expect(await balanceQty(id), 0);
    expect(await count('stock_outward'), 1);

    // The same estimation again returns the same bill, no second sale.
    await AgsLocalStorage.saveBill(e1, row(), stockItemId: id);
    expect(await count('bills'), 1);
    expect(await count('stock_outward'), 1);
    expect(bill['invoice_no'], isNotNull);

    // A different bill cannot sell the same single piece again.
    final e2 = await estimation();
    await expectLater(
        AgsLocalStorage.saveBill(e2, row(), stockItemId: id), throwsArgumentError);
    expect(await count('bills'), 1);
    expect(await balanceQty(id), 0);
  });

  test('12. Ledger and stock balance reconcile', () async {
    final id = await newItem();
    await purchase(id, qty: 3, gross: 30, stone: 3);
    await StockOutwardRepository.saveOutward(
      itemId: id, date: DateTime.now(), referenceNo: 'R-1',
      reason: StockOutwardRepository.reasons.first, quantity: 1,
      grossWeight: 10, stoneWeight: 1,
    );
    await StockAdjustmentRepository.save(
      itemId: id, increase: true, quantity: 1, grossWeight: 10, stoneWeight: 1,
      reason: 'Opening stock', confirmed: true,
    );
    expect(await balanceQty(id), 3);
    expect(await StockReportRepository.reconcile(), isEmpty);
  });
}
