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
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

Future<int> _supplier({String name = 'ABC Jewels'}) =>
    SupplierRepository.save(name: name, gstin: '33ABCDE1234F1Z5');

Future<int> _draft(int sup, String inv, List<int> items, {bool send = false}) =>
    PurchaseRepository.save(
      supplierId: sup,
      invoiceNo: inv,
      invoiceDate: DateTime.now(),
      rateBasis: PurchaseCalc.basisNet,
      gstMode: PurchaseCalc.gstExtra,
      gstPercent: 3,
      lines: [for (final i in items) PurchaseLineInput(itemId: i, rate: 6000)],
      sendForVerification: send,
    );

void main() {
  setUp(openTestDb);
  tearDown(closeTestDb);

  test('confirm adds stock, ledger IN (PURCHASE_BILL) and audit', () async {
    final sup = await _supplier();
    final item = await addItem();
    final bill = await _draft(sup, 'INV-001', [item]);
    await PurchaseRepository.confirm(bill);

    final bal = (await rows('SELECT * FROM stock_balance WHERE item_id = ?', [item])).single;
    expect(bal['quantity'], 1);
    expect(bal['gross_weight'], 10.0);
    expect(bal['stone_weight'], 1.0);
    expect(bal['net_weight'], 9.0);
    final led = (await rows('SELECT * FROM stock_ledger WHERE item_id = ?', [item])).single;
    expect(led['ref_type'], 'PURCHASE_BILL');
    expect(led['ref_id'], bill);
    expect(led['qty_in'], 1);
    expect(led['balance_qty'], 1);
    expect((await rows('SELECT status FROM purchase_bills WHERE id = ?', [bill])).single['status'], 'CONFIRMED');
    expect(await count('purchase_audit_history', "purchase_id = ? AND action = 'CONFIRMED'", [bill]), 1);
  });

  test('draft and pending purchases do not change stock', () async {
    final sup = await _supplier();
    final item = await addItem();
    final bill = await _draft(sup, 'INV-002', [item]);
    expect(await count('stock_balance'), 0);
    await PurchaseRepository.save(
      billId: bill,
      supplierId: sup,
      invoiceNo: 'INV-002',
      invoiceDate: DateTime.now(),
      rateBasis: PurchaseCalc.basisNet,
      gstMode: PurchaseCalc.gstNone,
      lines: [PurchaseLineInput(itemId: item, rate: 6000)],
      sendForVerification: true,
    );
    expect(await count('stock_balance'), 0);
    expect(await count('stock_ledger'), 0);
  });

  test('a failure in the last step rolls back stock, ledger and status', () async {
    final sup = await _supplier();
    final a = await addItem();
    final b = await addItem();
    final bill = await _draft(sup, 'INV-003', [a, b]);
    final db = await AgsLocalStorage.database;
    await db.execute(
        "CREATE TRIGGER boom BEFORE UPDATE ON purchase_bills WHEN NEW.status = 'CONFIRMED' BEGIN SELECT RAISE(ABORT, 'boom'); END");
    await expectLater(PurchaseRepository.confirm(bill), throwsA(anything));
    expect(await count('stock_balance'), 0);
    expect(await count('stock_ledger'), 0);
    expect((await rows('SELECT status FROM purchase_bills WHERE id = ?', [bill])).single['status'], 'DRAFT');
  });

  test('saveAndConfirm leaves no draft behind when it fails', () async {
    final sup = await _supplier();
    final a = await addItem();
    final db = await AgsLocalStorage.database;
    await db.execute(
        "CREATE TRIGGER boom BEFORE UPDATE ON purchase_bills WHEN NEW.status = 'CONFIRMED' BEGIN SELECT RAISE(ABORT, 'boom'); END");
    await expectLater(
      PurchaseRepository.saveAndConfirm(
        supplierId: sup,
        invoiceNo: 'INV-004',
        invoiceDate: DateTime.now(),
        rateBasis: PurchaseCalc.basisGross,
        gstMode: PurchaseCalc.gstNone,
        lines: [PurchaseLineInput(itemId: a, rate: 6000)],
      ),
      throwsA(anything),
    );
    expect(await count('purchase_bills'), 0);
    expect(await count('purchase_details'), 0);
    expect(await count('stock_ledger'), 0);
  });

  test('duplicate supplier invoice is rejected (code and UNIQUE index)', () async {
    final sup = await _supplier();
    final a = await addItem();
    final b = await addItem();
    await PurchaseRepository.confirm(await _draft(sup, 'INV-005', [a]));
    await expectLater(_draft(sup, 'inv 005', [b]), throwsA(isA<ArgumentError>()));

    final db = await AgsLocalStorage.database;
    Future<void> insertConfirmed(String no) => db.insert('purchase_bills', {
          'purchase_no': no,
          'supplier_id': sup,
          'supplier_invoice_no': 'INV-005',
          'normalized_invoice_no': 'INV005',
          'invoice_date': '2026-11-01',
          'rate_basis': 'NET',
          'gst_mode': 'NONE',
          'status': 'CONFIRMED',
        });
    await expectLater(insertConfirmed('PUR-9999'), throwsA(isA<DatabaseException>()));
  });

  test('each Item Code only once: same bill twice, stocked, sold', () async {
    final sup = await _supplier();
    final a = await addItem();
    await expectLater(_draft(sup, 'INV-006', [a, a]), throwsA(isA<ArgumentError>()));

    final stocked = await addItem();
    await StockInwardEntryRepository.confirm(
        type: StockInwardRules.opening, itemIds: [stocked]);
    await expectLater(_draft(sup, 'INV-007', [stocked]), throwsA(isA<StockRuleException>()));

    final sold = await addItem();
    await StockInwardEntryRepository.confirm(
        type: StockInwardRules.opening, itemIds: [sold]);
    await StockOutwardRepository.saveOutward(
      itemId: sold,
      date: DateTime.now(),
      referenceNo: 'R-1',
      reason: 'Gift / sample',
      quantity: 1,
      grossWeight: 10,
      stoneWeight: 1,
    );
    await expectLater(_draft(sup, 'INV-008', [sold]), throwsA(isA<StockRuleException>()));
  });

  test('item already in another draft purchase is refused', () async {
    final sup = await _supplier();
    final a = await addItem();
    await _draft(sup, 'INV-009', [a]);
    await expectLater(_draft(sup, 'INV-010', [a]), throwsA(isA<StockRuleException>()));
    await expectLater(
        PurchaseRepository.findItemForPurchase('x-none'), completion(isNull));
  });

  test('inactive supplier and inactive item are rejected', () async {
    final sup = await _supplier();
    final inactive = await addItem(status: 'INACTIVE');
    await expectLater(_draft(sup, 'INV-011', [inactive]), throwsA(isA<StockRuleException>()));

    final a = await addItem();
    final bill = await _draft(sup, 'INV-012', [a]);
    await SupplierRepository.save(
        id: sup, name: 'ABC Jewels', gstin: '33ABCDE1234F1Z5', isActive: false);
    await expectLater(PurchaseRepository.confirm(bill), throwsA(isA<ArgumentError>()));
    await expectLater(_draft(sup, 'INV-013', [await addItem()]), throwsA(isA<ArgumentError>()));
  });

  test('weights come from Item Master; changed master blocks confirm', () async {
    final sup = await _supplier();
    final a = await addItem();
    final bill = await _draft(sup, 'INV-014', [a]);
    final d = (await rows('SELECT * FROM purchase_details WHERE purchase_id = ?', [bill])).single;
    expect(d['gross_weight'], 10.0);
    expect(d['net_weight'], 9.0);
    final db = await AgsLocalStorage.database;
    await db.update('item_master', {'gross_weight': 12.0}, where: 'id = ?', whereArgs: [a]);
    await expectLater(PurchaseRepository.confirm(bill), throwsA(isA<ArgumentError>()));
    expect(await count('stock_balance'), 0);
  });

  test('Admin and GST Admin cannot use Purchase Management', () async {
    final sup = await _supplier();
    final a = await addItem();
    final bill = await _draft(sup, 'INV-015', [a]);
    for (final role in [AppRole.admin, AppRole.gstAdmin]) {
      signIn(role);
      await expectLater(PurchaseRepository.list(), throwsA(isA<PermissionDeniedException>()));
      await expectLater(PurchaseRepository.confirm(bill), throwsA(isA<PermissionDeniedException>()));
      await expectLater(_draft(sup, 'X-${role.id}', [a]), throwsA(isA<PermissionDeniedException>()));
      await expectLater(SupplierRepository.list(), throwsA(isA<PermissionDeniedException>()));
      await expectLater(
          StockInwardEntryRepository.confirm(type: StockInwardRules.opening, itemIds: [a]),
          throwsA(isA<PermissionDeniedException>()));
    }
  });

  test('old Purchase / Inward keeps working and is cross-checked', () async {
    final sup = await _supplier();
    final oldItem = await addItem();
    await StockInwardRepository.savePurchase(
      supplierName: 'ABC Jewels',
      supplierInvoiceNo: 'INV-9',
      purchaseDate: DateTime.now(),
      itemId: oldItem,
      grossWeight: 10,
      stoneWeight: 1,
      quantity: 1,
    );
    expect(await count('purchases'), 1);
    // same invoice in the new module -> rejected
    await expectLater(_draft(sup, 'inv 9', [await addItem()]), throwsA(isA<ArgumentError>()));

    // reverse: confirmed in the new module, then the old screen
    await PurchaseRepository.confirm(await _draft(sup, 'INV-5', [await addItem()]));
    await expectLater(
      StockInwardRepository.savePurchase(
        supplierName: 'ABC Jewels',
        supplierInvoiceNo: 'inv 5',
        purchaseDate: DateTime.now(),
        itemId: await addItem(),
        grossWeight: 10,
        stoneWeight: 1,
        quantity: 1,
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(await count('purchases'), 1);
  });
}
