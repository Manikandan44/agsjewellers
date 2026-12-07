
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../auth/app_role.dart';
import '../auth/auth_session.dart';
import '../../features/stock/stock_outward_repository.dart';

class AgsLocalStorage {
  static Database? _database;

  /// Tests only: open this path (e.g. [inMemoryDatabasePath]) instead of the
  /// real database file.
  @visibleForTesting
  static String? databasePathOverride;

  /// Tests only: close and forget the open database.
  @visibleForTesting
  static Future<void> resetForTest() async {
    await _database?.close();
    _database = null;
  }

  /// Set on an "Other phone" (Wi-Fi sync): every database call goes to the
  /// main phone instead of this phone's own file.
  static Database? remote;

  static Future<Database> get database async =>
      remote ?? await localDatabase;

  /// This phone's own database file (the main phone's shared data).
  static Future<Database> get localDatabase async {
    if (_database != null) return _database!;

    // Configure SQLite for Chrome Web.
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
    }

    final dbPath = databasePathOverride ??
        (kIsWeb
            ? 'ags_jewellers_web.db'
            : p.join(
                await getDatabasesPath(),
                'ags_jewellers.db',
              ));

    _database = await openDatabase(
      dbPath,
      version: 17,
      onConfigure: (db) async {
        // Enforce the REFERENCES of the purchase tables.
        await db.execute('PRAGMA foreign_keys = ON');
        // Full copy of the existing database file BEFORE any migration runs.
        await _backupBeforeUpgrade(db, dbPath);
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE customers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            location TEXT NOT NULL,
            mobile TEXT NOT NULL,
            idProofType TEXT,
            idProof TEXT,
            dob TEXT,
            anniversary TEXT,
            updatedAt TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE gold_rates (
            date TEXT PRIMARY KEY,
            rate24 REAL NOT NULL,
            rate22 REAL NOT NULL,
            rate18 REAL NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE estimations (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            customer_id INTEGER,
            item_name TEXT,
            purity TEXT,
            gold_rate REAL,
            gross_weight REAL,
            stone_weight REAL,
            net_gold_weight REAL,
            wastage REAL,
            making_charges REAL,
            gst REAL,
            final_total REAL,
            created_at TEXT,
            customer_name TEXT,
            mobile TEXT,
            making_type TEXT,
            making_input REAL,
            wastage_percentage REAL,
            gst_type TEXT,
            subtotal REAL,
            discount REAL,
            status TEXT,
            stock_item_code TEXT
          )
        ''');

        await _createBillsTable(db);
        await _addExchangeColumns(db);
        await _createUsersTable(db);
        await createStockTables(db);
        await _upgradeStockV10(db);
        await _upgradeStockV11(db);
        await _addItemSupplier(db);
        await _createCorrectionLog(db);
        await createPurchaseTables(db);
        await createStockInwardTables(db);
        await _createImmutabilityTriggers(db);
      },
      // Non-destructive upgrade: only ADD columns and tables.
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          const newColumns = <String, String>{
            'customer_name': 'TEXT',
            'mobile': 'TEXT',
            'making_type': 'TEXT',
            'making_input': 'REAL',
            'wastage_percentage': 'REAL',
            'gst_type': 'TEXT',
            'subtotal': 'REAL',
            'discount': 'REAL',
            'status': 'TEXT',
          };
          for (final entry in newColumns.entries) {
            try {
              await db.execute(
                'ALTER TABLE estimations ADD COLUMN ${entry.key} ${entry.value}',
              );
            } catch (_) {
              // Column already exists - safe to ignore.
            }
          }
        }
        if (oldVersion < 3) {
          await _createBillsTable(db);
        }
        if (oldVersion < 4) {
          try {
            await db.execute('ALTER TABLE bills ADD COLUMN invoice_no TEXT');
          } catch (_) {
            // Column already exists - safe to ignore.
          }
          await _numberOldBills(db);
        }
        if (oldVersion < 5) {
          await _useDashedInvoiceNumbers(db);
        }
        if (oldVersion < 6) {
          await _addRoleSupport(db);
        }
        if (oldVersion < 7) {
          await createStockTables(db);
        }
        if (oldVersion < 9) {
          await _createCorrectionLog(db);
        }
        if (oldVersion < 8) {
          await createStockTables(db); // adds item_categories + defaults
        }
        if (oldVersion < 10) {
          await _upgradeStockV10(db);
        }
        if (oldVersion < 11) {
          await _upgradeStockV11(db);
        }
        if (oldVersion < 14) {
          await createStockTables(db); // adds Earrings + Coin categories
        }
        if (oldVersion < 15) {
          // Stock item chosen in Estimation, so the bill can use the same piece.
          try {
            await db.execute('ALTER TABLE estimations ADD COLUMN stock_item_code TEXT');
          } catch (_) {
            // Column already exists - safe to ignore.
          }
        }
        if (oldVersion < 17) {
          // Optional supplier name on a stock item (column only).
          await _addItemSupplier(db);
        }
        if (oldVersion < 16) {
          // Optional gold exchange on estimations and bills (columns only).
          await _addExchangeColumns(db);
        }
        if (oldVersion < 12) {
          await createPurchaseTables(db);
        }
        if (oldVersion < 13) {
          await createStockInwardTables(db);
          await _createImmutabilityTriggers(db);
        }
      },
    );

    return _database!;
  }

  /// Optional supplier name on a stock item. Old items keep NULL.
  static Future<void> _addItemSupplier(Database db) async {
    try {
      await db.execute('ALTER TABLE item_master ADD COLUMN supplier_name TEXT');
    } catch (_) {
      // Column already exists - safe to ignore.
    }
  }

  /// Optional gold exchange: old records keep NULL, which is read as 0.
  static Future<void> _addExchangeColumns(Database db) async {
    const cols = [
      'exchange_weight',
      'exchange_wastage_percentage',
      'exchange_rate',
      'exchange_net_weight',
      'exchange_amount',
    ];
    for (final table in const ['estimations', 'bills']) {
      for (final c in cols) {
        try {
          await db.execute('ALTER TABLE $table ADD COLUMN $c REAL DEFAULT 0');
        } catch (_) {
          // Column already exists - safe to ignore.
        }
      }
    }
  }

  /// Item Master + per-category code counters + tag print log.
  /// Only adds new tables; existing data is never touched.
  static Future<void> createStockTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item_master (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_code TEXT NOT NULL UNIQUE,
        category TEXT NOT NULL,
        item_name TEXT NOT NULL,
        purity TEXT,
        gross_weight REAL,
        stone_weight REAL,
        net_weight REAL,
        status TEXT DEFAULT 'ACTIVE',
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item_code_counters (
        category TEXT PRIMARY KEY,
        last_no INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS item_categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        code_letter TEXT NOT NULL UNIQUE,
        created_at TEXT
      )
    ''');
    const defaults = [
      ['Chain', 'C'],
      ['Necklace', 'N'],
      ['Ring', 'R'],
      ['Bangle', 'B'],
      ['Other Gold', 'O'],
      ['Earrings', 'E'],
      ['Coin', 'K'],
    ];
    for (final d in defaults) {
      await db.insert(
        'item_categories',
        {
          'name': d[0],
          'code_letter': d[1],
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tag_print_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER,
        item_code TEXT,
        action TEXT,
        printed_by TEXT,
        printed_at TEXT
      )
    ''');
  }

  /// Stock management: barcode value + ACTIVE status on items, print count on
  /// the tag log, and the purchase / balance / ledger tables. Creating an item
  /// never touches these stock tables.
  static Future<void> _upgradeStockV10(Database db) async {
    Future<void> addColumn(String table, String column, String type) async {
      final cols = await db.rawQuery('PRAGMA table_info($table)');
      if (!cols.any((c) => c['name'] == column)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
      }
    }

    await addColumn('item_master', 'barcode_value', 'TEXT');
    await db.execute(
        'UPDATE item_master SET barcode_value = item_code WHERE barcode_value IS NULL');
    await db.execute(
        "UPDATE item_master SET status = 'ACTIVE' WHERE status = 'IN_STOCK' OR status IS NULL");
    await addColumn('tag_print_log', 'printed_by_id', 'INTEGER');
    await addColumn('tag_print_log', 'print_count', 'INTEGER');
    await createStockMovementTables(db);
  }

  /// Stock outward + adjustments, and gross/stone columns on the ledger so
  /// balance and ledger can be reconciled on every weight. Only adds.
  static Future<void> _upgradeStockV11(Database db) async {
    Future<void> addColumn(String table, String column, String type) async {
      final cols = await db.rawQuery('PRAGMA table_info($table)');
      if (!cols.any((c) => c['name'] == column)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
      }
    }

    for (final c in [
      'gross_weight_in',
      'gross_weight_out',
      'stone_weight_in',
      'stone_weight_out',
    ]) {
      await addColumn('stock_ledger', c, 'REAL NOT NULL DEFAULT 0');
    }
    // Purchases written before this version: copy their gross / stone in.
    await db.execute('''
      UPDATE stock_ledger SET
        gross_weight_in = COALESCE((SELECT gross_weight FROM purchases p WHERE p.id = stock_ledger.ref_id), 0),
        stone_weight_in = COALESCE((SELECT stone_weight FROM purchases p WHERE p.id = stock_ledger.ref_id), 0)
      WHERE ref_type = 'PURCHASE'
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_outward (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        outward_date TEXT NOT NULL,
        reference_no TEXT NOT NULL,
        reason TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'MANUAL',
        bill_id INTEGER,
        item_id INTEGER NOT NULL,
        item_code TEXT NOT NULL,
        item_name TEXT,
        quantity INTEGER NOT NULL,
        gross_weight REAL NOT NULL,
        stone_weight REAL NOT NULL,
        net_weight REAL NOT NULL,
        remarks TEXT,
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_stock_outward_ref_item ON stock_outward(reference_no COLLATE NOCASE, item_id)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_adjustments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        adjustment_date TEXT NOT NULL,
        item_id INTEGER NOT NULL,
        item_code TEXT NOT NULL,
        item_name TEXT,
        direction TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        gross_weight REAL NOT NULL,
        stone_weight REAL NOT NULL,
        net_weight REAL NOT NULL,
        reason TEXT NOT NULL,
        remarks TEXT,
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
  }

  /// Copies the database file next to itself before a migration. If the copy
  /// fails the migration is stopped, so the existing data is never at risk.
  static Future<void> _backupBeforeUpgrade(Database db, String path) async {
    if (kIsWeb || path == inMemoryDatabasePath) return;
    final version = await db.getVersion();
    if (version == 0 || version >= 13) return; // new database or already v13
    final source = File(path);
    if (!await source.exists()) return;
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    try {
      await source.copy('$path.backup_v${version}_before_v13_$stamp');
    } catch (e) {
      throw StateError('Could not back up the database before upgrading: $e');
    }
  }

  /// Opening Stock / Manual Stock Inward entries and the one-way setting that
  /// closes Opening Stock. Only adds tables.
  static Future<void> createStockInwardTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_inward_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_no TEXT NOT NULL UNIQUE,
        entry_type TEXT NOT NULL,
        entry_date TEXT NOT NULL,
        remarks TEXT,
        status TEXT NOT NULL DEFAULT 'CONFIRMED',
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_inward_entry_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL REFERENCES stock_inward_entries(id),
        item_id INTEGER NOT NULL REFERENCES item_master(id),
        item_code TEXT NOT NULL,
        gross_weight REAL NOT NULL,
        stone_weight REAL NOT NULL,
        net_weight REAL NOT NULL
      )
    ''');
    // One Item Code can be brought in through Opening / Manual inward once.
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_inward_items_item ON stock_inward_entry_items(item_id)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_settings (
        key TEXT PRIMARY KEY,
        value TEXT,
        updated_by TEXT,
        updated_at TEXT
      )
    ''');
  }

  /// Confirmed inward entries and confirmed purchases can not be edited or
  /// deleted, even by a bug in the app code.
  static Future<void> _createImmutabilityTriggers(Database db) async {
    const msg = 'Confirmed stock entries cannot be edited or deleted.';
    final statements = [
      'CREATE TRIGGER IF NOT EXISTS trg_inward_entries_no_update BEFORE UPDATE ON stock_inward_entries BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_inward_entries_no_delete BEFORE DELETE ON stock_inward_entries BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_inward_items_no_update BEFORE UPDATE ON stock_inward_entry_items BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_inward_items_no_delete BEFORE DELETE ON stock_inward_entry_items BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_purchase_confirmed_no_update BEFORE UPDATE ON purchase_bills WHEN OLD.status = \'CONFIRMED\' BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_purchase_confirmed_no_delete BEFORE DELETE ON purchase_bills WHEN OLD.status = \'CONFIRMED\' BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_purchase_details_confirmed_no_update BEFORE UPDATE ON purchase_details WHEN (SELECT status FROM purchase_bills WHERE id = OLD.purchase_id) = \'CONFIRMED\' BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
      'CREATE TRIGGER IF NOT EXISTS trg_purchase_details_confirmed_no_delete BEFORE DELETE ON purchase_details WHEN (SELECT status FROM purchase_bills WHERE id = OLD.purchase_id) = \'CONFIRMED\' BEGIN SELECT RAISE(ABORT, \'$msg\'); END',
    ];
    for (final s in statements) {
      await db.execute(s);
    }
  }

  /// Purchase Management (suppliers, purchase bills, details, audit).
  /// Only adds new tables; the old `purchases` table is not touched.
  static Future<void> createPurchaseTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier_code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        mobile TEXT,
        gstin TEXT,
        address TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_bills (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_no TEXT NOT NULL UNIQUE,
        supplier_id INTEGER NOT NULL REFERENCES suppliers(id),
        supplier_invoice_no TEXT NOT NULL,
        normalized_invoice_no TEXT NOT NULL,
        invoice_date TEXT NOT NULL,
        rate_basis TEXT NOT NULL,
        gst_mode TEXT NOT NULL,
        gst_percent REAL NOT NULL DEFAULT 0,
        items_total REAL NOT NULL DEFAULT 0,
        taxable_amount REAL NOT NULL DEFAULT 0,
        gst_amount REAL NOT NULL DEFAULT 0,
        grand_total REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        remarks TEXT,
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT,
        confirmed_by INTEGER,
        confirmed_by_name TEXT,
        confirmed_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_details (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_id INTEGER NOT NULL REFERENCES purchase_bills(id),
        item_id INTEGER NOT NULL REFERENCES item_master(id),
        item_code TEXT NOT NULL,
        item_name TEXT,
        category TEXT,
        purity TEXT,
        gross_weight REAL NOT NULL,
        stone_weight REAL NOT NULL,
        net_weight REAL NOT NULL,
        rate REAL NOT NULL,
        amount REAL NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_audit_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_id INTEGER NOT NULL REFERENCES purchase_bills(id),
        action TEXT NOT NULL,
        status TEXT,
        user_id INTEGER,
        user_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute(
        "CREATE UNIQUE INDEX IF NOT EXISTS idx_purchase_confirmed_invoice ON purchase_bills(supplier_id, normalized_invoice_no) WHERE status = 'CONFIRMED'");
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_purchase_status ON purchase_bills(status)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_purchase_supplier ON purchase_bills(supplier_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_purchase_details_bill ON purchase_details(purchase_id)');
  }

  static Future<void> createStockMovementTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier_name TEXT NOT NULL,
        supplier_invoice_no TEXT NOT NULL,
        purchase_date TEXT NOT NULL,
        item_id INTEGER NOT NULL,
        item_code TEXT NOT NULL,
        item_name TEXT,
        category TEXT,
        purity TEXT,
        gross_weight REAL NOT NULL,
        stone_weight REAL NOT NULL,
        net_weight REAL NOT NULL,
        quantity INTEGER NOT NULL,
        purchase_rate REAL,
        remarks TEXT,
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_balance (
        item_id INTEGER PRIMARY KEY,
        quantity INTEGER NOT NULL DEFAULT 0,
        gross_weight REAL NOT NULL DEFAULT 0,
        stone_weight REAL NOT NULL DEFAULT 0,
        net_weight REAL NOT NULL DEFAULT 0,
        updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_ledger (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        item_code TEXT NOT NULL,
        txn_type TEXT NOT NULL,
        ref_type TEXT,
        ref_id INTEGER,
        qty_in INTEGER NOT NULL DEFAULT 0,
        qty_out INTEGER NOT NULL DEFAULT 0,
        net_weight_in REAL NOT NULL DEFAULT 0,
        net_weight_out REAL NOT NULL DEFAULT 0,
        balance_qty INTEGER NOT NULL,
        balance_net_weight REAL NOT NULL,
        remarks TEXT,
        created_by INTEGER,
        created_by_name TEXT,
        created_at TEXT
      )
    ''');
  }

  /// Old copy of every estimation / bill the owner corrects.
  static Future<void> _createCorrectionLog(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS correction_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL,
        ref_id INTEGER,
        ref_code TEXT,
        old_values TEXT,
        corrected_by TEXT,
        corrected_at TEXT
      )
    ''');
  }

  static Future<void> _logCorrection(
    DatabaseExecutor db,
    String kind,
    int refId,
    String refCode,
    Map<String, Object?> oldRow,
  ) async {
    // Every edit of a saved estimation / bill is logged, whoever makes it.
    await db.insert('correction_log', {
      'kind': kind,
      'ref_id': refId,
      'ref_code': refCode,
      'old_values': jsonEncode(oldRow),
      'corrected_by': AuthSession.user?.displayName,
      'corrected_at': DateTime.now().toIso8601String(),
    });
  }

  /// True when a bill was already issued for this estimation.
  static Future<bool> estimationHasBill(int estimationId) async {
    final db = await database;
    final rows = await db.query('bills',
        columns: ['id'],
        where: 'estimation_id = ?',
        whereArgs: [estimationId],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// One saved estimation, to open it again for editing. Anyone who may use
  /// Estimation can edit an estimation that has no bill yet.
  static Future<Map<String, dynamic>?> getEstimationForCorrection(int id) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;
    final rows = await db.query('estimations',
        where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> _createBillsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS bills (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        estimation_id INTEGER NOT NULL UNIQUE,
        invoice_no TEXT,
        customer_name TEXT,
        mobile TEXT,
        location TEXT,
        item_name TEXT,
        purity TEXT,
        gold_rate REAL,
        gross_weight REAL,
        stone_weight REAL,
        net_gold_weight REAL,
        gold_value REAL,
        wastage_percentage REAL,
        wastage_value REAL,
        making_charges REAL,
        discount REAL,
        taxable_value REAL,
        gst_rate REAL,
        cgst REAL,
        sgst REAL,
        round_off REAL,
        total REAL,
        created_at TEXT,
        bill_type TEXT,
        created_by INTEGER,
        created_by_name TEXT
      )
    ''');
  }

  /// Invoice number: AGS-0YY-MM-serial.
  /// Example: AGS-026-11-001 is the first bill of November 2026. The serial
  /// starts again from 001 every month.
  static String _invoicePrefix(DateTime date) =>
      'AGS-${(date.year % 100).toString().padLeft(3, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-';

  static Future<String> _nextInvoiceNo(
    DatabaseExecutor db,
    DateTime date,
  ) async {
    final prefix = _invoicePrefix(date);
    final rows = await db.query(
      'bills',
      columns: ['invoice_no'],
      where: 'invoice_no LIKE ?',
      whereArgs: ['$prefix%'],
    );

    var last = 0;
    for (final row in rows) {
      final serial = int.tryParse(
        '${row['invoice_no']}'.substring(prefix.length),
      );
      if (serial != null && serial > last) last = serial;
    }
    return '$prefix${(last + 1).toString().padLeft(3, '0')}';
  }

  /// Gives bills made before this numbering existed a number from the month
  /// they were created, oldest first.
  static Future<void> _numberOldBills(Database db) async {
    final rows = await db.query(
      'bills',
      columns: ['id', 'created_at'],
      where: 'invoice_no IS NULL OR invoice_no = ?',
      whereArgs: [''],
      orderBy: 'id ASC',
    );
    for (final row in rows) {
      final created = DateTime.tryParse('${row['created_at']}') ?? DateTime.now();
      final number = await _nextInvoiceNo(db, created);
      await db.update(
        'bills',
        {'invoice_no': number},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  /// Bills numbered as AGS02611001 become AGS-026-11-001.
  static Future<void> _useDashedInvoiceNumbers(Database db) async {
    final rows = await db.query('bills', columns: ['id', 'invoice_no']);
    final oldFormat = RegExp(r'^AGS(\d{3})(\d{2})(\d{3,})$');
    for (final row in rows) {
      final match = oldFormat.firstMatch('${row['invoice_no']}');
      if (match == null) continue;
      await db.update(
        'bills',
        {'invoice_no': 'AGS-${match[1]}-${match[2]}-${match[3]}'},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  static Future<void> _createUsersTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL COLLATE NOCASE UNIQUE,
        display_name TEXT NOT NULL,
        role TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        salt TEXT NOT NULL,
        iterations INTEGER NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT,
        updated_at TEXT,
        created_by INTEGER,
        last_login_at TEXT
      )
    ''');
  }

  /// Version 6: user accounts and a bill type / creator on every bill.
  /// Only adds things; existing rows are kept and the old bills are
  /// labelled GST or Non-GST from the tax they already carry.
  static Future<void> _addRoleSupport(Database db) async {
    await _createUsersTable(db);
    const newColumns = <String, String>{
      'bill_type': 'TEXT',
      'created_by': 'INTEGER',
      'created_by_name': 'TEXT',
    };
    for (final entry in newColumns.entries) {
      try {
        await db.execute(
          'ALTER TABLE bills ADD COLUMN ${entry.key} ${entry.value}',
        );
      } catch (_) {
        // Column already exists - safe to ignore.
      }
    }
    await db.execute(
      "UPDATE bills SET bill_type = CASE "
      "WHEN COALESCE(cgst, 0) > 0 OR COALESCE(sgst, 0) > 0 "
      "THEN 'GST' ELSE 'NON_GST' END "
      "WHERE bill_type IS NULL OR bill_type = ''",
    );
  }

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  // CUSTOMERS

  static Future<List<Map<String, dynamic>>> getCustomers() async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;
    return db.query(
      'customers',
      orderBy: 'name COLLATE NOCASE ASC',
    );
  }

  /// Returns the id of an existing customer (matched by mobile, or by name when
  /// no mobile is given) or creates one. Existing customers are never changed.
  static Future<int?> ensureCustomer({
    required String name,
    required String mobile,
  }) async {
    AuthSession.require(AppPermission.estimation);
    final cleanName = name.trim();
    final cleanMobile = mobile.trim();
    if (cleanName.isEmpty) return null;

    final db = await database;
    final rows = cleanMobile.isNotEmpty
        ? await db.query(
            'customers',
            columns: ['id'],
            where: 'mobile = ?',
            whereArgs: [cleanMobile],
            limit: 1,
          )
        : await db.query(
            'customers',
            columns: ['id'],
            where: 'name = ? COLLATE NOCASE',
            whereArgs: [cleanName],
            limit: 1,
          );
    if (rows.isNotEmpty) return rows.first['id'] as int;

    return db.insert('customers', {
      'name': cleanName,
      'location': '',
      'mobile': cleanMobile,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  static Future<int> saveCustomer(
    Map<String, dynamic> customer,
  ) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;
    return db.insert(
      'customers',
      customer,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<void> updateCustomer(
    int id, {
    required String name,
    required String location,
    required String mobile,
    String? idProofType,
    String? idProof,
  }) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;
    await db.update(
      'customers',
      {
        'name': name.trim(),
        'location': location.trim(),
        'mobile': mobile.trim(),
        'idProofType': idProofType,
        'idProof': idProof?.trim(),
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Owner only. Estimates are kept; they keep their own copy of name/mobile.
  static Future<void> deleteCustomer(int id) async {
    AuthSession.require(AppPermission.corrections);
    final db = await database;
    await db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  // GOLD RATES

  static Future<Map<String, double>?> getGoldRate(
    DateTime date,
  ) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;

    final rows = await db.query(
      'gold_rates',
      where: 'date = ?',
      whereArgs: [dateKey(date)],
      limit: 1,
    );

    if (rows.isEmpty) return null;

    final row = rows.first;

    return {
      '24K': (row['rate24'] as num).toDouble(),
      '22K': (row['rate22'] as num).toDouble(),
      '18K': (row['rate18'] as num).toDouble(),
    };
  }

  static Future<void> saveGoldRate(
    DateTime date, {
    required double rate24K,
    required double rate22K,
    required double rate18K,
  }) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;

    await db.insert(
      'gold_rates',
      {
        'date': dateKey(date),
        'rate24': rate24K,
        'rate22': rate22K,
        'rate18': rate18K,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<List<Map<String, dynamic>>> getGoldRateHistory() async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;

    return db.query(
      'gold_rates',
      orderBy: 'date DESC',
    );
  }

  // ESTIMATIONS

  // An estimation counts as a GST estimation when GST was chosen for it.
  static const String _gstEstimationSql =
      "(COALESCE(gst, 0) > 0 OR "
      "(gst_type IS NOT NULL AND gst_type NOT IN ('', 'No GST')))";

  static bool _isGstEstimation(Map<String, dynamic> row) {
    final type = '${row['gst_type'] ?? ''}';
    final gst = (row['gst'] as num?)?.toDouble() ?? 0;
    return gst > 0 || (type.isNotEmpty && type != 'No GST');
  }

  /// True when GST was chosen for this estimation row.
  static bool isGstEstimation(Map<String, dynamic> row) => _isGstEstimation(row);

  /// GST Admin gets only the estimations that have GST. Admin and Super Admin
  /// get all of them.
  static Future<List<Map<String, dynamic>>> getEstimations() async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;

    return db.query(
      'estimations',
      where: AuthSession.gstEstimationsOnly ? _gstEstimationSql : null,
      orderBy: 'created_at DESC',
    );
  }

  static Future<int> saveEstimation(
    Map<String, dynamic> estimation,
  ) async {
    AuthSession.require(AppPermission.estimation);
    if (AuthSession.gstEstimationsOnly && !_isGstEstimation(estimation)) {
      throw const PermissionDeniedException(AppPermission.estimation);
    }
    final db = await database;

    return db.insert(
      'estimations',
      estimation,
    );
  }

  static Future<void> updateEstimation(
    int id,
    Map<String, dynamic> estimation, {
    bool correction = false,
  }) async {
    AuthSession.require(AppPermission.estimation);
    final db = await database;

    if (AuthSession.gstEstimationsOnly) {
      // GST Admin may only change estimations that have GST, and may not
      // turn them into No-GST ones.
      final existing = await db.query(
        'estimations',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (!_isGstEstimation(estimation) ||
          existing.isEmpty ||
          !_isGstEstimation(existing.first)) {
        throw const PermissionDeniedException(AppPermission.estimation);
      }
    }

    final before = await db.query('estimations',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (correction && before.isNotEmpty) {
      await _logCorrection(db, 'ESTIMATION', id,
          'EST-${'$id'.padLeft(4, '0')}', before.first);
    }

    await db.update(
      'estimations',
      estimation,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // REPORTS (Super Admin only)

  /// Bills created from [from] to [to] (both days included), newest first.
  static Future<List<Map<String, dynamic>>> getBillsBetween(
    DateTime from,
    DateTime to,
  ) async {
    AuthSession.require(AppPermission.reports);
    final db = await database;
    return db.query(
      'bills',
      where: 'substr(created_at, 1, 10) BETWEEN ? AND ?',
      whereArgs: [dateKey(from), dateKey(to)],
      orderBy: 'id DESC',
    );
  }

  /// Estimations created from [from] to [to] (both days included), newest first.
  static Future<List<Map<String, dynamic>>> getEstimationsBetween(
    DateTime from,
    DateTime to,
  ) async {
    AuthSession.require(AppPermission.reports);
    final db = await database;
    return db.query(
      'estimations',
      where: 'substr(created_at, 1, 10) BETWEEN ? AND ?',
      whereArgs: [dateKey(from), dateKey(to)],
      orderBy: 'id DESC',
    );
  }

  // BILLS

  /// Only bills the signed-in user is allowed to see are returned: GST
  /// Admin gets GST bills only, Admin and Super Admin get both.
  static Future<List<Map<String, dynamic>>> getBills({String? billType}) async {
    final allowed = [
      for (final type in BillType.all)
        if ((billType == null || billType == type) &&
            AuthSession.canViewBillType(type))
          type,
    ];
    if (allowed.isEmpty) return [];

    final db = await database;
    return db.query(
      'bills',
      where: 'bill_type IN (${List.filled(allowed.length, '?').join(',')})',
      whereArgs: allowed,
      orderBy: 'id DESC',
    );
  }

  /// One estimation has one bill. Once issued, the bill is final: asking
  /// again returns the same bill unchanged.
  ///
  /// If [stockItemId] is given, the sale of that stock item is recorded in the
  /// SAME transaction: when stock is not available the whole bill is rolled
  /// back (no bill, no invoice number used), and when the bill fails stock is
  /// untouched. A bill that already exists never takes stock a second time.
  static Future<Map<String, dynamic>> saveBill(
    int estimationId,
    Map<String, dynamic> bill, {
    int? stockItemId,
    int stockQuantity = 1,
    bool allowWithoutStock = false,
  }) async {
    // Bills start from an estimation, and the bill type needs its own
    // permission (GST Admin can view GST bills but cannot create them).
    AuthSession.require(AppPermission.estimation);
    final type = bill['bill_type'] == BillType.gst ? BillType.gst : BillType.nonGst;
    if (!AuthSession.canCreateBillType(type)) {
      throw const PermissionDeniedException(AppPermission.createBills);
    }

    final db = await database;

    return db.transaction((txn) async {
      final customer = await txn.rawQuery(
        'SELECT c.location FROM estimations e '
        'JOIN customers c ON c.id = e.customer_id WHERE e.id = ?',
        [estimationId],
      );
      final row = <String, dynamic>{
        ...bill,
        'bill_type': type,
        'estimation_id': estimationId,
        'location': customer.isEmpty ? '' : customer.first['location'] ?? '',
      };

      final existing = await txn.query(
        'bills',
        columns: ['id', 'bill_type'],
        where: 'estimation_id = ?',
        whereArgs: [estimationId],
        limit: 1,
      );

      final int id;
      if (existing.isEmpty) {
        // Every new bill must sell a stock item (GST and Non-GST alike).
        if (stockItemId == null && !allowWithoutStock) {
          throw ArgumentError(
              'Select the stock item being sold before generating the bill.');
        }
        final now = DateTime.now();
        row['created_at'] = now.toIso8601String();
        row['invoice_no'] = await _nextInvoiceNo(txn, now);
        row['created_by'] = AuthSession.user?.id;
        row['created_by_name'] = AuthSession.user?.displayName;
        id = await txn.insert('bills', row);
        if (stockItemId != null) {
          await StockOutwardRepository.recordBillSale(
            txn,
            itemId: stockItemId,
            quantity: stockQuantity,
            billId: id,
            invoiceNo: '${row['invoice_no']}',
            customerName: '${row['customer_name'] ?? ''}',
          );
        }
      } else {
        // An issued bill is final: it is never changed or overwritten, not
        // even by the owner. Asking again just returns the same bill.
        id = existing.first['id'] as int;
      }

      final saved = await txn.query(
        'bills',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      return saved.first;
    });
  }
}
