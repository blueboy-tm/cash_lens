import 'package:cash_lens/logic/financial_core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parse integer minor units without floating point', () {
    expect(MinorUnits.parse('10.50', 2), 1050);
    expect(MinorUnits.parse('-0.01', 2), -1);
    expect(MinorUnits.parse('6300000', 0), 6300000);
    expect(MinorUnits.parse('+1.2', 2), 120);
    expect(() => MinorUnits.parse('1.001', 2), throwsFormatException);
    expect(() => MinorUnits.parse('5e2', 2), throwsFormatException);
    expect(() => MinorUnits.parse('9007199254740992', 0), throwsRangeError);
    expect(() => MinorUnits.sum([MinorUnits.max, 1]), throwsRangeError);
    expect(MinorUnits.sum([MinorUnits.max, -MinorUnits.max]), 0);
  });

  test('exact rate accounts for different currency exponents', () {
    final x = CurrencySpec(code: 'x', name: 'Fixture X', exponent: 2);
    final y = CurrencySpec(code: 'y', name: 'Fixture Y', exponent: 0);
    expect(
        ExactExchangeRate(
                source: x,
                destination: y,
                sourceMinor: 105000,
                destinationMinor: 6300000)
            .fraction,
        '6000/1');
  });

  test('proportional allocations round symmetrically and reconcile', () {
    expect(MinorUnits.proportional(1, 1, 2), 1);
    expect(MinorUnits.proportional(-1, 1, 2), -1);
    expect(MinorUnits.proportional(50, 3, 7), 21);
    expect(MinorUnits.proportional(50, 7, 7), 50);
    expect(() => MinorUnits.proportional(50, 8, 7), throwsArgumentError);
  });
}
