/// Exact monetary arithmetic with a portable, explicitly bounded integer range.
/// Rates and intermediate products use BigInt, never binary floating point.
abstract final class MinorUnits {
  static const int max = 9007199254740991;
  static const int maxExponent = 8;

  static int checked(BigInt amount) {
    if (amount.abs() > BigInt.from(max)) {
      throw RangeError('Money exceeds the supported minor-unit range');
    }
    return amount.toInt();
  }

  static int validate(int amount) => checked(BigInt.from(amount));

  static int sum(Iterable<int> values) =>
      checked(values.fold(BigInt.zero, (a, b) => a + BigInt.from(b)));

  static int parse(String text, int exponent) {
    if (exponent < 0 || exponent > maxExponent) {
      throw RangeError('Unsupported currency precision');
    }
    final match =
        RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(text.trim());
    if (match == null) throw const FormatException('Invalid decimal amount');
    final fraction = match.group(3) ?? '';
    if (fraction.length > exponent) {
      throw const FormatException('Amount exceeds currency precision');
    }
    final digits = match.group(2)! + fraction.padRight(exponent, '0');
    final magnitude = BigInt.parse(digits);
    return checked(match.group(1) == '-' ? -magnitude : magnitude);
  }

  /// Round a signed rational to the nearest minor unit, ties away from zero.
  static int roundedRatio(BigInt numerator, BigInt denominator) {
    if (denominator <= BigInt.zero) {
      throw ArgumentError('Positive denominator required');
    }
    final magnitude = numerator.abs();
    final q = magnitude ~/ denominator;
    final remainder = magnitude.remainder(denominator);
    final rounded =
        q + (remainder * BigInt.two >= denominator ? BigInt.one : BigInt.zero);
    return checked(numerator.isNegative ? -rounded : rounded);
  }

  /// Cumulative allocation prevents repeated rounding from losing a residual.
  static int proportional(int total, int settled, int whole) {
    if (whole <= 0 || settled < 0 || settled > whole) {
      throw ArgumentError('Invalid allocation fraction');
    }
    return roundedRatio(
        BigInt.from(total) * BigInt.from(settled), BigInt.from(whole));
  }
}

class CurrencySpec {
  CurrencySpec(
      {required String code, required this.name, required this.exponent})
      : code = code.trim().toUpperCase() {
    if (!RegExp(r'^[A-Z0-9_-]{1,16}$').hasMatch(this.code) ||
        name.trim().isEmpty ||
        exponent < 0 ||
        exponent > MinorUnits.maxExponent) {
      throw ArgumentError('Invalid currency definition');
    }
  }

  final String code;
  final String name;
  final int exponent;

  int parse(String amount) => MinorUnits.parse(amount, exponent);
}

class ExactExchangeRate {
  ExactExchangeRate({
    required CurrencySpec source,
    required CurrencySpec destination,
    required int sourceMinor,
    required int destinationMinor,
  })  : numerator = BigInt.from(destinationMinor) *
            BigInt.from(10).pow(source.exponent),
        denominator = BigInt.from(sourceMinor) *
            BigInt.from(10).pow(destination.exponent) {
    if (sourceMinor <= 0 ||
        destinationMinor <= 0 ||
        source.code == destination.code) {
      throw ArgumentError('Invalid exchange quantities');
    }
    MinorUnits.validate(sourceMinor);
    MinorUnits.validate(destinationMinor);
  }

  final BigInt numerator;
  final BigInt denominator;

  /// Destination major units per source major unit, represented exactly.
  String get fraction {
    final divisor = numerator.gcd(denominator);
    return '${numerator ~/ divisor}/${denominator ~/ divisor}';
  }
}

/// An explicit quote in source major units per one destination major unit.
/// Convert either direction with exact rational arithmetic and the target
/// currency's precision. Both actual amounts still go into the journal.
class ExchangeQuote {
  ExchangeQuote(String sourcePerDestination) {
    final match = RegExp(r'^([0-9]{1,18})(?:\.([0-9]{1,12}))?$')
        .firstMatch(sourcePerDestination.trim());
    if (match == null) throw const FormatException('Invalid exchange rate');
    final fraction = match.group(2) ?? '';
    numerator = BigInt.parse(match.group(1)! + fraction);
    denominator = BigInt.from(10).pow(fraction.length);
    if (numerator <= BigInt.zero) {
      throw const FormatException('Rate must be positive');
    }
  }
  late final BigInt numerator, denominator;

  int sourceFor(int destinationMinor, CurrencySpec source,
          CurrencySpec destination) =>
      MinorUnits.roundedRatio(
          BigInt.from(destinationMinor) *
              numerator *
              BigInt.from(10).pow(source.exponent),
          denominator * BigInt.from(10).pow(destination.exponent));

  int destinationFor(
          int sourceMinor, CurrencySpec source, CurrencySpec destination) =>
      MinorUnits.roundedRatio(
          BigInt.from(sourceMinor) *
              denominator *
              BigInt.from(10).pow(destination.exponent),
          numerator * BigInt.from(10).pow(source.exponent));
}
