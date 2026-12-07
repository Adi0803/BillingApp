import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'data/bill_repo.dart';
import 'data/customer_repo.dart';
import 'data/models.dart';
import 'data/product_repo.dart';
import 'data/sample_data.dart';
import 'data/settings_repo.dart';
import 'logic/bill_editor_controller.dart';
import 'services/backup_files.dart';
import 'services/file_store.dart';
import 'services/invoice_files.dart';

class AppRepos {
  AppRepos(this.db)
      : products = ProductRepo(db),
        customers = CustomerRepo(db),
        bills = BillRepo(db),
        settings = SettingsRepo(db);

  final Database db;
  final ProductRepo products;
  final CustomerRepo customers;
  final BillRepo bills;
  final SettingsRepo settings;
}

/// The product list, kept in memory for instant search.
class ProductsModel extends ChangeNotifier {
  ProductsModel(this.repo);

  final ProductRepo repo;
  List<Product> items = const [];

  Future<void> load() async {
    items = await repo.all();
    notifyListeners();
  }

  Future<Product> add(Product product) async {
    final saved = await repo.insert(product);
    await load();
    return saved;
  }

  Future<void> save(Product product) async {
    await repo.update(product);
    await load();
  }

  Future<void> delete(int id) async {
    await repo.delete(id);
    await load();
  }
}

/// Shop details and the next invoice number.
class ShopModel extends ChangeNotifier {
  ShopModel(this.repo);

  final SettingsRepo repo;
  ShopProfile profile = const ShopProfile();
  int nextNumber = 1;

  String get nextInvoiceNo => formatInvoiceNo(profile.invoicePrefix, nextNumber);

  Future<void> load() async {
    profile = await repo.loadShop();
    nextNumber = await repo.nextInvoiceNumber();
    notifyListeners();
  }

  Future<void> save(ShopProfile profile, int nextNumber) async {
    await repo.saveShop(profile);
    await repo.setNextInvoiceNumber(nextNumber);
    await load();
  }
}

/// Bumped whenever bills or customers change, so lists reload.
class DataEvents extends ChangeNotifier {
  int version = 0;

  void changed() {
    version++;
    notifyListeners();
  }
}

enum Section { billing, products, bills }

/// Which drawer section is showing.
class ShellController extends ChangeNotifier {
  Section section = Section.billing;

  void go(Section next) {
    if (next == section) return;
    section = next;
    notifyListeners();
  }
}

/// Everything the app needs, loaded once at start-up.
class AppState {
  AppState._(
    this.repos,
    this.files,
    this.invoices,
    this.backupFiles,
    this.products,
    this.shop,
    this.billing,
  );

  final AppRepos repos;
  final FileStore files;
  final InvoiceFiles invoices;
  final BackupFiles backupFiles;
  final ProductsModel products;
  final ShopModel shop;
  final BillEditorController billing;
  final shell = ShellController();
  final events = DataEvents();

  /// [invoiceFiles] and [backupFiles] let tests replace how files are
  /// handed to and taken from other apps.
  static Future<AppState> load(
    Database db,
    FileStore files, {
    InvoiceFiles Function(FileStore files)? invoiceFiles,
    BackupFiles backupFiles = const BackupFiles(),
  }) async {
    final repos = AppRepos(db);
    final products = ProductsModel(repos.products);
    final shop = ShopModel(repos.settings);
    await Future.wait([products.load(), shop.load()]);
    final draft = await repos.settings.loadDraft();
    final billing = BillEditorController.draft(
      settings: repos.settings,
      shopGstin: () => shop.profile.gstin,
      initial: draft,
    );
    final invoices = invoiceFiles?.call(files) ?? InvoiceFiles(files);
    return AppState._(repos, files, invoices, backupFiles, products, shop, billing);
  }

  Future<int> loadSampleData() async {
    final added = await loadSampleDataInto(repos);
    await Future.wait([products.load(), shop.load()]);
    billing.refreshAutoTaxMode();
    return added;
  }

  /// After a backup was imported: every list and the shop details reload.
  Future<void> reloadAll() async {
    await Future.wait([products.load(), shop.load()]);
    billing.refreshAutoTaxMode();
    events.changed();
  }
}

Future<int> loadSampleDataInto(AppRepos repos) =>
    loadSampleData(repos.products, repos.settings);
