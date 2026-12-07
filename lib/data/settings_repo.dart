import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'models.dart';

const kvShop = 'shop';
const kvNextInvoiceNo = 'next_invoice_no';
const kvDraft = 'draft';

/// Small key-value settings: shop details, next invoice number, draft bill.
class SettingsRepo {
  SettingsRepo(this.db);

  final DatabaseExecutor db;

  Future<String?> get(String key) async {
    final rows = await db.query('kv', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> set(String key, String? value) async {
    if (value == null) {
      await db.delete('kv', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('kv', {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<ShopProfile> loadShop() async {
    final json = await get(kvShop);
    if (json == null) return const ShopProfile();
    return ShopProfile.fromJson((jsonDecode(json) as Map).cast<String, Object?>());
  }

  Future<void> saveShop(ShopProfile shop) =>
      set(kvShop, jsonEncode(shop.toJson()));

  Future<int> nextInvoiceNumber() async =>
      int.tryParse(await get(kvNextInvoiceNo) ?? '') ?? 1;

  Future<void> setNextInvoiceNumber(int number) =>
      set(kvNextInvoiceNo, '$number');

  Future<Bill?> loadDraft() async {
    final json = await get(kvDraft);
    if (json == null) return null;
    try {
      return Bill.fromJson((jsonDecode(json) as Map).cast<String, Object?>());
    } on Object {
      // A damaged draft should never stop the app from opening.
      return null;
    }
  }

  Future<void> saveDraft(Bill? draft) =>
      set(kvDraft, draft == null ? null : jsonEncode(draft.toJson()));
}

/// KB + 400 -> KB000400.
String formatInvoiceNo(String prefix, int number) =>
    '${prefix.trim().toUpperCase()}${number.toString().padLeft(6, '0')}';
