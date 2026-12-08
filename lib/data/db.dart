import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the app's SQLite database (creating the tables on first run).
class AppDatabase {
  static const fileName = 'billing.db';
  static const version = 1;

  static Future<Database> open({DatabaseFactory? factory, String? path}) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await dbFactory.getDatabasesPath(), fileName);
    return dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          final batch = db.batch();
          for (final statement in _schema) {
            batch.execute(statement);
          }
          await batch.commit(noResult: true);
        },
      ),
    );
  }

  static const _schema = [
    '''
    CREATE TABLE products(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE COLLATE NOCASE,
      name TEXT NOT NULL,
      unit TEXT NOT NULL,
      unit_size INTEGER NOT NULL DEFAULT 1,
      rate_paise INTEGER NOT NULL,
      hsn TEXT NOT NULL DEFAULT '',
      gst_bp INTEGER NOT NULL DEFAULT 1800,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE customers(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      phone TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      address TEXT NOT NULL DEFAULT '',
      gstin TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE bills(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_no TEXT NOT NULL UNIQUE,
      invoice_date TEXT NOT NULL,
      customer_id INTEGER REFERENCES customers(id) ON DELETE SET NULL,
      cust_phone TEXT NOT NULL,
      cust_name TEXT NOT NULL,
      cust_address TEXT NOT NULL,
      cust_gstin TEXT NOT NULL,
      site TEXT NOT NULL DEFAULT '',
      po_no TEXT NOT NULL DEFAULT '',
      po_date TEXT,
      tax_mode TEXT NOT NULL,
      subtotal_paise INTEGER NOT NULL,
      tax_paise INTEGER NOT NULL,
      round_off_paise INTEGER NOT NULL,
      total_paise INTEGER NOT NULL,
      shop_json TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX bills_customer ON bills(customer_id)',
    'CREATE INDEX bills_date ON bills(invoice_date)',
    '''
    CREATE TABLE bill_lines(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      bill_id INTEGER NOT NULL REFERENCES bills(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      product_id INTEGER REFERENCES products(id) ON DELETE SET NULL,
      code TEXT NOT NULL,
      name TEXT NOT NULL,
      unit TEXT NOT NULL,
      unit_size INTEGER NOT NULL,
      hsn TEXT NOT NULL,
      qty INTEGER NOT NULL,
      rate_paise INTEGER NOT NULL,
      gst_bp INTEGER NOT NULL,
      amount_paise INTEGER NOT NULL
    )''',
    'CREATE INDEX bill_lines_bill ON bill_lines(bill_id)',
    'CREATE TABLE kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  ];
}

/// Turns user text into a LIKE pattern that matches it anywhere, treating
/// % and _ literally. Use with `ESCAPE '\'`.
String likeAnywhere(String text) {
  final escaped = text
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
  return '%$escaped%';
}

int nowMillis() => DateTime.now().millisecondsSinceEpoch;
