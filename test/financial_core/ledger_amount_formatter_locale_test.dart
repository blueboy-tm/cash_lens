import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/ledger_amount_formatter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue value(String text, [int? offset]) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset ?? text.length),
    );

TextEditingValue type(LedgerAmountFormatter formatter, String text) {
  var current = value('');
  for (final char in text.split('')) {
    final offset = current.selection.extentOffset;
    current = formatter.formatEditUpdate(current,
        value(current.text.replaceRange(offset, offset, char), offset + 1));
  }
  return current;
}

void main() {
  const comma = LedgerAmountFormatter(precision: 2, decimalComma: true);
  const dot = LedgerAmountFormatter(precision: 2);

  test('decimal keystrokes cannot turn 1,50 into 150', () {
    for (final formatter in [comma, dot]) {
      final result = type(formatter, '1,50');
      expect(result.text, '1.50');
      expect(result.selection.extentOffset, 4);
      expect(normalizeLedgerAmount(result.text), '1.50');
      expect(type(formatter, '1.50').text, '1.50');
      expect(type(formatter, '1234,50').text, '1,234.50');
      expect(type(formatter, '1234567,89').text, '1,234,567.89');
    }
  });

  test('localized and canonical clipboard decimals retain exact units', () {
    for (final text in [
      '1,50',
      '1.234,50',
      '1,234.50',
      '1\u202f234,50',
      '۱٬۲۳۴٫۵۰',
      '١٬٢٣٤٫٥٠'
    ]) {
      final result = comma.formatEditUpdate(value(''), value(text));
      expect(result.text, text == '1,50' ? '1.50' : '1,234.50', reason: text);
      expect(result.selection.extentOffset, result.text.length);
    }
    expect(dot.formatEditUpdate(value(''), value('1,234.50')).text, '1,234.50');
    expect(dot.formatEditUpdate(value(''), value('1,234')).text, '1,234');
    expect(dot.formatEditUpdate(value(''), value('1,5')).text, '');
  });

  test('ambiguous and malformed clipboard values are rejected, not scaled', () {
    for (final text in [
      '1,234',
      '1.234',
      '1,23,456',
      '1.23,45',
      '1 23,45',
      '1,2.3',
      '12,34.56',
      '1,00.00',
      'x1,50'
    ]) {
      expect(comma.formatEditUpdate(value(''), value(text)).text, '',
          reason: text);
    }
    const selected = TextEditingValue(
        text: '1234', selection: TextSelection(baseOffset: 0, extentOffset: 4));
    expect(comma.formatEditUpdate(selected, value('1,234')), selected);
    expect(comma.formatEditUpdate(value(''), value('1.234.567')).text,
        '1,234,567');
  });

  test('zero and excess currency precision preserve decimal; save blocks', () {
    const zero = LedgerAmountFormatter(precision: 0, decimalComma: true);
    expect(type(zero, '4,5').text, '4.5');
    expect(zero.errorFor(type(zero, '4,5').text), isNotNull);
    expect(comma.errorFor(type(comma, '1,501').text), isNotNull);
    expect(comma.errorFor(type(comma, '1,50').text), isNull);
    expect(type(zero, '۶۰۰۰۰۰۰۰').text, '60,000,000');
  });

  test('editing existing groups preserves grouping and logical cursor', () {
    final edit =
        comma.formatEditUpdate(value('1,234.50', 3), value('1,2934.50', 4));
    expect(edit.text, '12,934.50');
    expect(edit.selection.extentOffset, 4);
    final backspace =
        comma.formatEditUpdate(value('1,234', 2), value('1234', 1));
    expect(backspace.text, '234');
    expect(backspace.selection.extentOffset, 0);
    expect(
        comma.formatEditUpdate(value('1,234'), value('1,234,')).text, '1,234.');
  });

  test('IME completion normalizes a composed comma decimal', () {
    const old = TextEditingValue(
        text: '1,50',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4));
    expect(comma.formatEditUpdate(old, value('1,50')).text, '1.50');
  });

  test('negative localized amount and decimal-only starting input', () {
    const signed =
        LedgerAmountFormatter(precision: 2, signed: true, decimalComma: true);
    expect(type(signed, '-1,50').text, '-1.50');
    expect(type(signed, ',50').text, '0.50');
    expect(type(comma, '-1,50').text, '1.50');
  });
}
