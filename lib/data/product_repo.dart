import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'models.dart';

class DuplicateCodeException implements Exception {
  const DuplicateCodeException(this.code);
  final String code;

  @override
  String toString() => 'Code $code is already used by another product';
}

class ProductRepo {
  ProductRepo(this.db);

  final Database db;

  Future<List<Product>> all() async {
    final rows = await db.query('products', orderBy: 'code COLLATE NOCASE');
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> byId(int id) async {
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  Future<bool> codeTaken(String code, {int? exceptId}) async {
    final rows = await db.query(
      'products',
      columns: ['id'],
      where: exceptId == null ? 'code = ?' : 'code = ? AND id != ?',
      whereArgs: exceptId == null ? [code] : [code, exceptId],
    );
    return rows.isNotEmpty;
  }

  Future<Product> insert(Product product) async {
    final now = nowMillis();
    try {
      final id = await db.insert('products', {
        ...product.toMap(),
        'created_at': now,
        'updated_at': now,
      });
      return product.copyWith(id: id);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateCodeException(product.code);
      rethrow;
    }
  }

  Future<void> update(Product product) async {
    try {
      await db.update(
        'products',
        {...product.toMap(), 'updated_at': nowMillis()},
        where: 'id = ?',
        whereArgs: [product.id],
      );
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateCodeException(product.code);
      rethrow;
    }
  }

  Future<void> delete(int id) =>
      db.delete('products', where: 'id = ?', whereArgs: [id]);
}
