import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:flutter/material.dart';

class BalanceView extends StatelessWidget {
  const BalanceView(this.balance, {super.key, this.style});
  final double balance;
  final TextStyle? style;

  Color? get color => balance == 0
      ? null
      : balance > 0
          ? CashLensTheme.positive
          : CashLensTheme.negative;

  String get sign => balance == 0
      ? ''
      : balance > 0
          ? '+'
          : '-';

  @override
  Widget build(BuildContext context) {
    return Text(
      sign + CashLensTheme.formatAmount(context, balance.abs()),
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
      style: style != null
          ? style!.copyWith(color: color ?? style!.color)
          : TextStyle(color: color),
    );
  }
}
