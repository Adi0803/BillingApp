import '../logic/bill_math.dart';
import '../logic/dates.dart';

const Object _unset = Object();

/// "FEET" when one unit is one foot, "2 METER" when one unit is 2 metres.
String unitLabelOf(String unit, int unitSize) =>
    unitSize == 1 ? unit : '$unitSize $unit';

class Product {
  const Product({
    this.id,
    required this.code,
    required this.name,
    required this.unit,
    this.unitSize = 1,
    required this.ratePaise,
    this.hsn = '',
    this.gstBp = 1800,
  });

  factory Product.fromMap(Map<String, Object?> map) => Product(
        id: map['id'] as int?,
        code: map['code'] as String,
        name: map['name'] as String,
        unit: map['unit'] as String,
        unitSize: map['unit_size'] as int,
        ratePaise: map['rate_paise'] as int,
        hsn: map['hsn'] as String,
        gstBp: map['gst_bp'] as int,
      );

  final int? id;
  final String code;
  final String name;
  final String unit;
  final int unitSize;
  final int ratePaise;
  final String hsn;
  final int gstBp;

  String get unitLabel => unitLabelOf(unit, unitSize);

  Map<String, Object?> toMap() => {
        'code': code,
        'name': name,
        'unit': unit,
        'unit_size': unitSize,
        'rate_paise': ratePaise,
        'hsn': hsn,
        'gst_bp': gstBp,
      };

  Product copyWith({int? id}) => Product(
        id: id ?? this.id,
        code: code,
        name: name,
        unit: unit,
        unitSize: unitSize,
        ratePaise: ratePaise,
        hsn: hsn,
        gstBp: gstBp,
      );
}

class Customer {
  const Customer({
    this.id,
    required this.phone,
    required this.name,
    this.address = '',
    this.gstin = '',
  });

  factory Customer.fromMap(Map<String, Object?> map) => Customer(
        id: map['id'] as int?,
        phone: map['phone'] as String,
        name: map['name'] as String,
        address: map['address'] as String,
        gstin: map['gstin'] as String,
      );

  final int? id;
  final String phone;
  final String name;
  final String address;
  final String gstin;
}

class CustomerSummary {
  const CustomerSummary({
    required this.customer,
    required this.billCount,
    required this.totalPaise,
    this.lastBillDate,
  });

  final Customer customer;
  final int billCount;
  final int totalPaise;
  final DateTime? lastBillDate;
}

/// One line of a bill. Every product detail is copied in, so later edits to
/// the product list never change a bill that was already made.
class BillLine {
  const BillLine({
    this.productId,
    required this.code,
    required this.name,
    required this.unit,
    this.unitSize = 1,
    this.hsn = '',
    required this.qty,
    required this.ratePaise,
    required this.gstBp,
  });

  factory BillLine.fromProduct(Product p, int qty) => BillLine(
        productId: p.id,
        code: p.code,
        name: p.name,
        unit: p.unit,
        unitSize: p.unitSize,
        hsn: p.hsn,
        qty: qty,
        ratePaise: p.ratePaise,
        gstBp: p.gstBp,
      );

  factory BillLine.fromJson(Map<String, Object?> json) => BillLine(
        productId: json['product_id'] as int?,
        code: json['code'] as String,
        name: json['name'] as String,
        unit: json['unit'] as String,
        unitSize: json['unit_size'] as int,
        hsn: json['hsn'] as String,
        qty: json['qty'] as int,
        ratePaise: json['rate_paise'] as int,
        gstBp: json['gst_bp'] as int,
      );

  final int? productId;
  final String code;
  final String name;
  final String unit;
  final int unitSize;
  final String hsn;
  final int qty;
  final int ratePaise;
  final int gstBp;

  int get amountPaise => qty * ratePaise;
  String get unitLabel => unitLabelOf(unit, unitSize);

  BillLine withQty(int qty) => BillLine(
        productId: productId,
        code: code,
        name: name,
        unit: unit,
        unitSize: unitSize,
        hsn: hsn,
        qty: qty,
        ratePaise: ratePaise,
        gstBp: gstBp,
      );

  BillLine withProductId(int? productId) => BillLine(
        productId: productId,
        code: code,
        name: name,
        unit: unit,
        unitSize: unitSize,
        hsn: hsn,
        qty: qty,
        ratePaise: ratePaise,
        gstBp: gstBp,
      );

  /// Same product and price as [other] (quantity ignored).
  bool sameItemAs(BillLine other) =>
      code == other.code &&
      name == other.name &&
      ratePaise == other.ratePaise &&
      unit == other.unit &&
      unitSize == other.unitSize &&
      hsn == other.hsn &&
      gstBp == other.gstBp;

  Map<String, Object?> toJson() => {
        'product_id': productId,
        'code': code,
        'name': name,
        'unit': unit,
        'unit_size': unitSize,
        'hsn': hsn,
        'qty': qty,
        'rate_paise': ratePaise,
        'gst_bp': gstBp,
      };
}

class ShopProfile {
  const ShopProfile({
    this.name = '',
    this.phones = '',
    this.address = '',
    this.email = '',
    this.website = '',
    this.gstin = '',
    this.bankName = '',
    this.accountNo = '',
    this.ifsc = '',
    this.branch = '',
    this.invoicePrefix = 'INV',
    this.footer = '',
    this.headerImagePath,
    this.stampImagePath,
  });

  factory ShopProfile.fromJson(Map<String, Object?> json) => ShopProfile(
        name: json['name'] as String? ?? '',
        phones: json['phones'] as String? ?? '',
        address: json['address'] as String? ?? '',
        email: json['email'] as String? ?? '',
        website: json['website'] as String? ?? '',
        gstin: json['gstin'] as String? ?? '',
        bankName: json['bank_name'] as String? ?? '',
        accountNo: json['account_no'] as String? ?? '',
        ifsc: json['ifsc'] as String? ?? '',
        branch: json['branch'] as String? ?? '',
        invoicePrefix: json['invoice_prefix'] as String? ?? 'INV',
        footer: json['footer'] as String? ?? '',
        headerImagePath: json['header_image'] as String?,
        stampImagePath: json['stamp_image'] as String?,
      );

  final String name;
  final String phones;
  final String address;
  final String email;
  final String website;
  final String gstin;
  final String bankName;
  final String accountNo;
  final String ifsc;
  final String branch;
  final String invoicePrefix;
  final String footer;
  final String? headerImagePath;
  final String? stampImagePath;

  bool get isSet => name.trim().isNotEmpty;

  Map<String, Object?> toJson() => {
        'name': name,
        'phones': phones,
        'address': address,
        'email': email,
        'website': website,
        'gstin': gstin,
        'bank_name': bankName,
        'account_no': accountNo,
        'ifsc': ifsc,
        'branch': branch,
        'invoice_prefix': invoicePrefix,
        'footer': footer,
        'header_image': headerImagePath,
        'stamp_image': stampImagePath,
      };
}

/// A bill: the one being written (draft, no invoice number yet) or a
/// generated one.
class Bill {
  const Bill({
    this.id,
    this.invoiceNo,
    required this.invoiceDate,
    this.customerId,
    this.custPhone = '',
    this.custName = '',
    this.custAddress = '',
    this.custGstin = '',
    this.site = '',
    this.poNo = '',
    this.poDate,
    this.taxMode = TaxMode.intra,
    this.taxModeManual = false,
    this.lines = const [],
    this.shop,
    this.createdAt,
  });

  factory Bill.empty() => Bill(invoiceDate: dateOnly(DateTime.now()));

  /// Restores a draft saved with [toJson].
  factory Bill.fromJson(Map<String, Object?> json) => Bill(
        id: json['id'] as int?,
        invoiceNo: json['invoice_no'] as String?,
        invoiceDate: tryParseIsoDate(json['invoice_date'] as String?) ??
            dateOnly(DateTime.now()),
        customerId: json['customer_id'] as int?,
        custPhone: json['cust_phone'] as String? ?? '',
        custName: json['cust_name'] as String? ?? '',
        custAddress: json['cust_address'] as String? ?? '',
        custGstin: json['cust_gstin'] as String? ?? '',
        site: json['site'] as String? ?? '',
        poNo: json['po_no'] as String? ?? '',
        poDate: tryParseIsoDate(json['po_date'] as String?),
        taxMode: taxModeFromName(json['tax_mode'] as String?),
        taxModeManual: json['tax_mode_manual'] as bool? ?? false,
        lines: [
          for (final line in (json['lines'] as List<Object?>? ?? const []))
            BillLine.fromJson((line as Map).cast<String, Object?>()),
        ],
      );

  final int? id;
  final String? invoiceNo;
  final DateTime invoiceDate;
  final int? customerId;
  final String custPhone;
  final String custName;
  final String custAddress;
  final String custGstin;
  final String site;
  final String poNo;
  final DateTime? poDate;
  final TaxMode taxMode;

  /// True once the user picked CGST+SGST / IGST by hand; stops the automatic
  /// choice from overriding it.
  final bool taxModeManual;
  final List<BillLine> lines;

  /// Seller details as they were when the bill was generated.
  final ShopProfile? shop;
  final DateTime? createdAt;

  bool get hasCustomer => custName.trim().isNotEmpty && custPhone.isNotEmpty;
  bool get isSaved => id != null;
  bool get isBlank =>
      lines.isEmpty &&
      !hasCustomer &&
      site.isEmpty &&
      poNo.isEmpty &&
      poDate == null;

  BillTotals get totals => computeTotals(
        lines.map((l) => (amountPaise: l.amountPaise, gstBp: l.gstBp)),
        taxMode,
      );

  Bill copyWith({
    Object? id = _unset,
    Object? invoiceNo = _unset,
    DateTime? invoiceDate,
    Object? customerId = _unset,
    String? custPhone,
    String? custName,
    String? custAddress,
    String? custGstin,
    String? site,
    String? poNo,
    Object? poDate = _unset,
    TaxMode? taxMode,
    bool? taxModeManual,
    List<BillLine>? lines,
    Object? shop = _unset,
    Object? createdAt = _unset,
  }) =>
      Bill(
        id: identical(id, _unset) ? this.id : id as int?,
        invoiceNo:
            identical(invoiceNo, _unset) ? this.invoiceNo : invoiceNo as String?,
        invoiceDate: invoiceDate ?? this.invoiceDate,
        customerId: identical(customerId, _unset)
            ? this.customerId
            : customerId as int?,
        custPhone: custPhone ?? this.custPhone,
        custName: custName ?? this.custName,
        custAddress: custAddress ?? this.custAddress,
        custGstin: custGstin ?? this.custGstin,
        site: site ?? this.site,
        poNo: poNo ?? this.poNo,
        poDate: identical(poDate, _unset) ? this.poDate : poDate as DateTime?,
        taxMode: taxMode ?? this.taxMode,
        taxModeManual: taxModeManual ?? this.taxModeManual,
        lines: lines ?? this.lines,
        shop: identical(shop, _unset) ? this.shop : shop as ShopProfile?,
        createdAt: identical(createdAt, _unset)
            ? this.createdAt
            : createdAt as DateTime?,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'invoice_no': invoiceNo,
        'invoice_date': isoDate(invoiceDate),
        'customer_id': customerId,
        'cust_phone': custPhone,
        'cust_name': custName,
        'cust_address': custAddress,
        'cust_gstin': custGstin,
        'site': site,
        'po_no': poNo,
        'po_date': poDate == null ? null : isoDate(poDate!),
        'tax_mode': taxMode.name,
        'tax_mode_manual': taxModeManual,
        'lines': [for (final line in lines) line.toJson()],
      };
}

/// A row in the bills list.
class BillSummary {
  const BillSummary({
    required this.id,
    required this.invoiceNo,
    required this.invoiceDate,
    required this.custName,
    required this.custPhone,
    required this.totalPaise,
    required this.itemCount,
  });

  final int id;
  final String invoiceNo;
  final DateTime invoiceDate;
  final String custName;
  final String custPhone;
  final int totalPaise;
  final int itemCount;
}
