import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/features/purchase/purchase_calc.dart';
import 'package:gold_shop_app/features/purchase/purchase_repository.dart';
import 'package:gold_shop_app/features/purchase/supplier_repository.dart';
import 'package:gold_shop_app/features/stock/stock_inward_entry_repository.dart';
import 'package:gold_shop_app/features/stock/stock_inward_repository.dart';
import 'package:gold_shop_app/features/stock/stock_inward_rules.dart';
import 'package:gold_shop_app/features/stock/stock_outward_repository.dart';
import 'package:gold_shop_app/features/stock/stock_report_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

const _opening = StockInwardRules.opening;
const _manual = StockInwardRules.manual;

void main() {
  setUp(openTestDb);
  tearDown(closeTestDb);

  test('Opening Stock: stock, ledger OPENING_STOCK, weights from Item Master', () async {
    final a = await addItem();
    final b = await addItem();
    await StockInwardEntryRepository.confirm(
        type: _opening, remarks: 'initial', itemIds: [a, b]);
    expect(await count('stock_balance', 'quantity = 1'), 2);
    final led = await rows("SELECT * FROM stock_ledger WHERE ref_type = 'OPENING_STOCK'");
    expect(led.length, 2);
    expect(led.first['qty_in'], 1);
    final entry = (await rows('SELECT * FROM stock_inward_entries')).single;
    expect(entry['entry_no'], 'OPS-0001');
    final items = await rows('SELECT * FROM stock_inward_entry_items ORDER BY id');
    expect(items.first['gross_weight'], 10.0);
    expect(items.first['net_weight'], 9.0);
    expect(await StockReportRepository.reconcile(), isEmpty);
  });

  test('Manual Inward needs remarks and is dated today', () async {
    final a = await addItem();
    await expectLater(
        StockInwardEntryRepository.confirm(type: _manual, itemIds: [a]),
        throwsA(isA<ArgumentError>()));
    await StockInwardEntryRepository.confirm(
      type: _manual,
      date: DateTime(2020, 1, 1),
      remarks: 'found in safe',
      itemIds: [a],
    );
    final entry = (await rows('SELECT * FROM stock_inward_entries')).single;
    expect(entry['entry_no'], 'MIN-0001');
    expect(entry['entry_date'], DateTime.now().toIso8601String().substring(0, 10));
    expect(await count('stock_ledger', "ref_type = 'MANUAL_INWARD'"), 1);
  });

  test('an Item Code can be brought in only once, by any workflow', () async {
    final sup = await SupplierRepository.save(name: 'ABC', gstin: '33ABCDE1234F1Z5');
    final a = await addItem();
    await StockInwardEntryRepository.confirm(type: _opening, itemIds: [a]);
    await expectLater(
        StockInwardEntryRepository.confirm(type: _manual, remarks: 'x', itemIds: [a]),
        throwsA(isA<StockRuleException>()));
    await expectLater(
      PurchaseRepository.save(
        supplierId: sup,
        invoiceNo: 'I-1',
        invoiceDate: DateTime.now(),
        rateBasis: PurchaseCalc.basisPiece,
        gstMode: PurchaseCalc.gstNone,
        lines: [PurchaseLineInput(itemId: a, rate: 100)],
      ),
      throwsA(isA<StockRuleException>()),
    );
  });

  test('a failing item rolls back the whole inward batch', () async {
    final a = await addItem();
    final bad = await addItem(status: 'INACTIVE');
    await expectLater(
        StockInwardEntryRepository.confirm(type: _opening, itemIds: [a, bad]),
        throwsA(isA<StockRuleException>()));
    expect(await count('stock_inward_entries'), 0);
    expect(await count('stock_inward_entry_items'), 0);
    expect(await count('stock_balance'), 0);
    expect(await count('stock_ledger'), 0);
  });

  test('closing Opening Stock blocks opening but not manual inward', () async {
    final a = await addItem();
    final b = await addItem();
    expect(await StockInwardEntryRepository.isOpeningClosed(), isFalse);
    await StockInwardEntryRepository.closeOpeningStock();
    expect(await StockInwardEntryRepository.isOpeningClosed(), isTrue);
    await expectLater(
        StockInwardEntryRepository.confirm(type: _opening, itemIds: [a]),
        throwsA(isA<ArgumentError>()));
    await StockInwardEntryRepository.confirm(type: _manual, remarks: 'new', itemIds: [b]);
    expect(await count('stock_balance'), 1);
  });

  test('confirmed entries cannot be edited or deleted', () async {
    final sup = await SupplierRepository.save(name: 'ABC', gstin: '33ABCDE1234F1Z5');
    final a = await addItem();
    final b = await addItem();
    await StockInwardEntryRepository.confirm(type: _opening, itemIds: [a]);
    final bill = await PurchaseRepository.save(
      supplierId: sup,
      invoiceNo: 'I-2',
      invoiceDate: DateTime.now(),
      rateBasis: PurchaseCalc.basisPiece,
      gstMode: PurchaseCalc.gstNone,
      lines: [PurchaseLineInput(itemId: b, rate: 100)],
    );
    await PurchaseRepository.confirm(bill);
    final db = await AgsLocalStorage.database;
    await expectLater(db.rawUpdate("UPDATE stock_inward_entries SET remarks = 'x'"),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.rawDelete('DELETE FROM stock_inward_entries'),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.rawUpdate("UPDATE stock_inward_entry_items SET gross_weight = 1"),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.rawUpdate("UPDATE purchase_bills SET remarks = 'x' WHERE id = $bill"),
        throwsA(isA<DatabaseException>()));
    await expectLater(db.rawDelete('DELETE FROM purchase_details WHERE purchase_id = $bill'),
        throwsA(isA<DatabaseException>()));
  });

  test('billing deducts stock for GST and Non-GST, whatever the inward source', () async {
    final a = await addItem(code: 'AGSGC-9001');
    final b = await addItem(code: 'AGSGC-9002');
    await StockInwardEntryRepository.confirm(type: _opening, itemIds: [a]);
    await StockInwardEntryRepository.confirm(type: _manual, remarks: 'r', itemIds: [b]);
    final db = await AgsLocalStorage.database;

    final gstItem =
        await StockOutwardRepository.findAvailableForBilling('AGSGC-9001', billType: 'GST');
    final nonGstItem =
        await StockOutwardRepository.findAvailableForBilling('AGSGC-9002', billType: 'NON_GST');
    expect(gstItem, isNotNull);
    expect(nonGstItem, isNotNull);

    await db.transaction((txn) async {
      await StockOutwardRepository.recordBillSale(txn,
          itemId: a, quantity: 1, billId: 1, invoiceNo: 'INV-1', customerName: 'C');
      await StockOutwardRepository.recordBillSale(txn,
          itemId: b, quantity: 1, billId: 2, invoiceNo: 'INV-2', customerName: 'C');
    });
    expect(await count('stock_balance', 'quantity = 0'), 2);
    expect(await count('stock_outward', "source = 'BILL'"), 2);
    expect(await count('stock_ledger', "ref_type = 'BILL' AND qty_out = 1"), 2);
    expect(await StockReportRepository.reconcile(), isEmpty);
  });

  test('camera/lookup rights: Admin both bill types, GST Admin GST only', () async {
    final a = await addItem(code: 'AGSGC-9101');
    await StockInwardEntryRepository.confirm(type: _opening, itemIds: [a]);
    signIn(AppRole.admin);
    expect(await StockOutwardRepository.findAvailableForBilling('AGSGC-9101', billType: 'GST'), isNotNull);
    expect(await StockOutwardRepository.findAvailableForBilling('AGSGC-9101', billType: 'NON_GST'), isNotNull);
    signIn(AppRole.gstAdmin);
    expect(await StockOutwardRepository.findAvailableForBilling('AGSGC-9101', billType: 'GST'), isNotNull);
    await expectLater(
        StockOutwardRepository.findAvailableForBilling('AGSGC-9101', billType: 'NON_GST'),
        throwsA(isA<PermissionDeniedException>()));
    await expectLater(StockOutwardRepository.findAvailable('AGSGC-9101'),
        throwsA(isA<PermissionDeniedException>()));
  });

  test('Stock Inward report lists all sources; Purchase report only purchases', () async {
    final sup = await SupplierRepository.save(name: 'ABC', gstin: '33ABCDE1234F1Z5');
    final op = await addItem();
    final mi = await addItem();
    final oldItem = await addItem();
    final newItem = await addItem();
    await StockInwardEntryRepository.confirm(type: _opening, itemIds: [op]);
    await StockInwardEntryRepository.confirm(type: _manual, remarks: 'r', itemIds: [mi]);
    await StockInwardRepository.savePurchase(
      supplierName: 'Old Supplier',
      supplierInvoiceNo: 'O-1',
      purchaseDate: DateTime.now(),
      itemId: oldItem,
      grossWeight: 10,
      stoneWeight: 1,
      quantity: 1,
    );
    final bill = await PurchaseRepository.save(
      supplierId: sup,
      invoiceNo: 'N-1',
      invoiceDate: DateTime.now(),
      rateBasis: PurchaseCalc.basisNet,
      gstMode: PurchaseCalc.gstNone,
      lines: [PurchaseLineInput(itemId: newItem, rate: 6000)],
    );
    await PurchaseRepository.confirm(bill);

    final from = DateTime.now().subtract(const Duration(days: 1));
    final to = DateTime.now().add(const Duration(days: 1));
    final inward = await StockReportRepository.inward(from, to);
    expect(inward.map((r) => r['ref_type']).toSet(),
        {'OPENING_STOCK', 'MANUAL_INWARD', 'PURCHASE', 'PURCHASE_BILL'});
    expect(inward.length, 4);
    final purchases = await StockReportRepository.purchases(from, to);
    expect(purchases.length, 2);
    expect(await StockReportRepository.reconcile(), isEmpty);
  });
}
