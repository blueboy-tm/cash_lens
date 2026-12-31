import 'package:flutter/services.dart';

/// Currency-aware, exact decimal input (no double/implicit cent shifting).
/// Accepts Persian/Arabic digits, keeps a logical cursor when grouping, and
/// lets validation report excess precision rather than silently changing digits.
class LedgerAmountFormatter extends TextInputFormatter {
  const LedgerAmountFormatter({required this.precision, this.signed = false});
  final int precision;
  final bool signed;

  String _ascii(String text) {
    const persian = '۰۱۲۳۴۵۶۷۸۹', arabic = '٠١٢٣٤٥٦٧٨٩';
    var s = text.replaceAll('٬', ',').replaceAll('٫', '.').replaceAll('−', '-');
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
    }
    return s;
  }

  String? errorFor(String text) {
    final raw = _ascii(text).replaceAll(',', '');
    if (!raw.contains('.')) return null;
    if (precision == 0) return 'این ارز اعشار ندارد؛ مبلغ را اصلاح کنید.';
    if (raw.split('.').last.length > precision) {
      return 'حداکثر $precision رقم اعشار مجاز است.';
    }
    return null;
  }

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (!newValue.composing.isCollapsed) return newValue;
    final original = _ascii(newValue.text);
    var raw = original.replaceAll(',', '');
    int logical(int offset) => original
        .substring(0, offset.clamp(0, original.length))
        .replaceAll(',', '')
        .length;
    var base = logical(newValue.selection.baseOffset);
    var extent = logical(newValue.selection.extentOffset);
    // Backspacing just the group separator should remove the preceding digit
    // rather than immediately reinserting the comma and trapping the cursor.
    if (oldValue.selection.isCollapsed &&
        newValue.selection.isCollapsed &&
        oldValue.text.length == newValue.text.length + 1 &&
        oldValue.selection.baseOffset == newValue.selection.baseOffset + 1 &&
        oldValue.selection.baseOffset > 0 &&
        oldValue.text[oldValue.selection.baseOffset - 1] == ',' &&
        raw == _ascii(oldValue.text).replaceAll(',', '') &&
        base > 0) {
      raw = raw.replaceRange(base - 1, base, '');
      base--;
      extent = base;
    }
    if (!RegExp(signed ? r'^-?[0-9]*(\.[0-9]*)?$' : r'^[0-9]*(\.[0-9]*)?$')
        .hasMatch(raw)) {
      return oldValue;
    }
    // Preserve an attempted decimal (even with too much precision) instead
    // of silently turning e.g. typing 4.5 into 45. Validation blocks saving.
    if (raw.length > 64) return oldValue;
    // Reject malformed grouping in a pasted value, but allow ordinary edits
    // within the previous grouped value (the formatter will regroup them).
    if (original.contains(',') &&
        newValue.text.length - oldValue.text.length > 1 &&
        !RegExp(r'^-?[0-9]{1,3}(,[0-9]{3})+(\.[0-9]*)?$').hasMatch(original)) {
      return oldValue;
    }
    if (raw.startsWith('.') || raw.startsWith('-.')) {
      final where = raw.startsWith('-') ? 1 : 0;
      raw = raw.replaceRange(where, where, '0');
      if (base >= where) base++;
      if (extent >= where) extent++;
    }
    final sign = raw.startsWith('-') ? '-' : '';
    final digits = raw.substring(sign.length).split('.');
    final formatted = sign +
        digits.first
            .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',') +
        (digits.length == 2 ? '.${digits.last}' : '');
    int display(int count) {
      if (count <= 0) return 0;
      var seen = 0;
      for (var i = 0; i < formatted.length; i++) {
        if (formatted[i] != ',') seen++;
        if (seen == count) return i + 1;
      }
      return formatted.length;
    }

    return TextEditingValue(
        text: formatted,
        selection: TextSelection(
            baseOffset: display(base), extentOffset: display(extent)));
  }
}
