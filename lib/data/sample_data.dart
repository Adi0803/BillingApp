import 'models.dart';
import 'product_repo.dart';
import 'settings_repo.dart';

/// Dummy shop for trying the app out. Replace it in Shop details.
const sampleShop = ShopProfile(
  name: 'DEMO BOREWELLS & HARDWARE',
  phones: '98765 43210, 91234 56789',
  address: 'Shop No. 1, Main Road, Pune - 411001',
  email: 'demo@example.com',
  website: 'www.example.com',
  gstin: '27ABCDE1234F1Z0',
  bankName: 'Demo Bank',
  accountNo: '000123456789',
  ifsc: 'DEMO0001234',
  branch: 'Pune',
  invoicePrefix: 'DB',
  footer: 'Borewell Drilling · Earthing Pit Installation · '
      'Borewell Flushing & Cleaning · Rain Water Harvesting',
);

const sampleProducts = [
  Product(
      code: 'BODR5',
      name: 'Borewell Drilling 5" Inch',
      unit: 'FEET',
      ratePaise: 11000,
      hsn: '998711'),
  Product(
      code: 'BODR6',
      name: 'Borewell Drilling 6" Inch',
      unit: 'FEET',
      ratePaise: 10000,
      hsn: '998711'),
  Product(
      code: 'PVC140',
      name: '140 MM PVC Casing Pipe (Jay Kisan) 6 KG',
      unit: 'FEET',
      ratePaise: 35000,
      hsn: '39172390'),
  Product(
      code: 'PVC180',
      name: '180 MM PVC Casing Pipe (Jay Kisan) 6 KG',
      unit: 'FEET',
      ratePaise: 40000,
      hsn: '39172390'),
  Product(
      code: 'WIRE2M',
      name: 'Copper Wire Spool',
      unit: 'METER',
      unitSize: 2,
      ratePaise: 18000,
      hsn: '8544'),
  Product(
      code: 'METALKG',
      name: 'Metal Chunks',
      unit: 'KG',
      ratePaise: 9500,
      hsn: '7204'),
  Product(
      code: 'PUMP1HP',
      name: 'Submersible Pump 1 HP',
      unit: 'PCS',
      ratePaise: 1250000,
      hsn: '8413'),
];

/// Adds the sample products (skipping codes already in use) and the sample
/// shop details if none are set yet.
Future<int> loadSampleData(ProductRepo products, SettingsRepo settings) async {
  var added = 0;
  for (final product in sampleProducts) {
    if (await products.codeTaken(product.code)) continue;
    await products.insert(product);
    added++;
  }
  final shop = await settings.loadShop();
  if (!shop.isSet) await settings.saveShop(sampleShop);
  return added;
}
