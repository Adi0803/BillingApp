import 'package:sqflite/sqflite.dart';

import '../logic/dates.dart';
import 'db.dart';
import 'models.dart';

class PhoneTakenException implements Exception {
  const PhoneTakenException(this.owner);
  final Customer owner;

  @override
  String toString() => '${owner.phone} already belongs to ${owner.name}';
}

/// Customers are identified by their 10-digit phone number.
class CustomerRepo {
  CustomerRepo(this.db);

  final Database db;

  /// Up to [limit] customers whose number contains [digits], most recently
  /// used first. With no digits, the most recent customers.
  Future<List<Customer>> suggest(String digits, {int limit = 3}) async {
    final rows = await db.query(
      'customers',
      where: digits.isEmpty ? null : r"phone LIKE ? ESCAPE '\'",
      whereArgs: digits.isEmpty ? null : [likeAnywhere(digits)],
      orderBy: 'updated_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(Customer.fromMap).toList();
  }

  Future<Customer?> byPhone(String phone) async {
    final rows =
        await db.query('customers', where: 'phone = ?', whereArgs: [phone]);
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  Future<Customer?> byId(int id) async {
    final rows = await db.query('customers', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  /// Saves the details against the phone number: a new number creates a
  /// customer, a known one updates that customer.
  Future<Customer> saveByPhone(Customer details) async {
    return db.transaction((txn) async {
      final now = nowMillis();
      final values = {
        'name': details.name,
        'address': details.address,
        'gstin': details.gstin,
        'updated_at': now,
      };
      final existing = await txn.query('customers',
          columns: ['id'], where: 'phone = ?', whereArgs: [details.phone]);
      if (existing.isEmpty) {
        final id = await txn.insert('customers', {
          ...values,
          'phone': details.phone,
          'created_at': now,
        });
        return Customer(
          id: id,
          phone: details.phone,
          name: details.name,
          address: details.address,
          gstin: details.gstin,
        );
      }
      final id = existing.first['id'] as int;
      await txn.update('customers', values, where: 'id = ?', whereArgs: [id]);
      return Customer(
        id: id,
        phone: details.phone,
        name: details.name,
        address: details.address,
        gstin: details.gstin,
      );
    });
  }

  /// Updates a known customer, including a change of phone number.
  Future<void> update(Customer customer) async {
    final owner = await byPhone(customer.phone);
    if (owner != null && owner.id != customer.id) {
      throw PhoneTakenException(owner);
    }
    await db.update(
      'customers',
      {
        'phone': customer.phone,
        'name': customer.name,
        'address': customer.address,
        'gstin': customer.gstin,
        'updated_at': nowMillis(),
      },
      where: 'id = ?',
      whereArgs: [customer.id],
    );
  }

  /// Every customer with their bills so far: the one with the latest bill
  /// first, then customers with no bills yet, newest first.
  Future<List<CustomerSummary>> summaries({String query = ''}) async {
    final q = query.trim();
    // SQLite puts NULLs last in DESC order: customers with no bills go last.
    final rows = await db.rawQuery('''
      SELECT c.*,
             COUNT(b.id) AS bill_count,
             COALESCE(SUM(b.total_paise), 0) AS total_paise,
             MAX(b.invoice_date) AS last_date,
             MAX(b.created_at) AS last_created
      FROM customers c
      LEFT JOIN bills b ON b.customer_id = c.id
      ${q.isEmpty ? '' : r"WHERE c.name LIKE ? ESCAPE '\' OR c.phone LIKE ? ESCAPE '\'"}
      GROUP BY c.id
      ORDER BY last_date DESC, last_created DESC, c.updated_at DESC, c.id DESC
    ''', q.isEmpty ? null : [likeAnywhere(q), likeAnywhere(q)]);
    return [
      for (final row in rows)
        CustomerSummary(
          customer: Customer.fromMap(row),
          billCount: row['bill_count'] as int,
          totalPaise: row['total_paise'] as int,
          lastBillDate: tryParseIsoDate(row['last_date'] as String?),
        ),
    ];
  }
}
