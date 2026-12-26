import '../core/formatters.dart';

class Product {
  final String id;
  final String name;
  final String? hsnCode;
  final String? unit;
  final double defaultRate;
  final double defaultGstPct;

  const Product({
    required this.id,
    required this.name,
    this.hsnCode,
    this.unit,
    required this.defaultRate,
    required this.defaultGstPct,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'] as String,
    name: json['name'] as String,
    hsnCode: json['hsn_code'] as String?,
    unit: json['unit'] as String?,
    defaultRate: AppFormat.parseNum(json['default_rate']),
    defaultGstPct: AppFormat.parseNum(json['default_gst_pct'], 18),
  );

  Map<String, dynamic> toPayload() => {
    'name': name.trim(),
    'hsn_code': hsnCode,
    'unit': unit,
    'default_rate': defaultRate,
    'default_gst_pct': defaultGstPct,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  };
}
