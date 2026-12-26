import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

class AppFormat {
  static final NumberFormat _inAmount = NumberFormat('#,##,##0.00', 'en_IN');
  static final DateFormat _date = DateFormat('dd/MM/yyyy');

  static String amount(num value) => _inAmount.format(value);
  static String rupee(num value) => '₹${_inAmount.format(value)}';
  static String plain2(num value) => value.toStringAsFixed(2);
  static String qty3(num value) => value.toStringAsFixed(3);
  static String date(DateTime dt) => _date.format(dt);

  static String balance(num amount, String dcType) =>
      '${_inAmount.format(amount.abs())} $dcType';

  /// Positive = DB (receivable), Negative = CR (payable).
  static String signedBalance(num signed) => signed >= 0
      ? '${_inAmount.format(signed)} DB'
      : '${_inAmount.format(signed.abs())} CR';

  static double parseNum(dynamic value, [double fallback = 0]) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? fallback;
  }

  static String? nullIfBlank(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Forces uppercase while typing on both Windows keyboards and mobile.
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}
