import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_masked_text2/flutter_masked_text2.dart';

class AmountInput extends StatefulWidget {
  const AmountInput({
    super.key,
    required this.onChanged,
    this.value,
    this.hideToggleButtons = false,
  });
  final Function(double value) onChanged;
  final double? value;
  final bool hideToggleButtons;

  @override
  State<AmountInput> createState() => _AmountInputState();
}

class _AmountInputState extends State<AmountInput> {
  late final amount = MoneyMaskedTextController(
    decimalSeparator: '.',
    thousandSeparator: ',',
    initialValue: widget.value != null
        ? widget.value! < 0
            ? widget.value! * -1
            : widget.value!
        : 0.0,
  );
  late bool negative = widget.value != null ? widget.value! < 0 : false;

  void selectNegative(bool value) {
    if (negative == value) return;
    setState(() => negative = value);
    callOnChanged();
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  callOnChanged() {
    if (negative) {
      widget.onChanged.call(amount.numberValue * -1);
    } else {
      widget.onChanged.call(amount.numberValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextFormField(
          validator: (value) {
            if (value == '0.00') {
              return 'مبلغ باید بیشتر از صفر باشد.';
            }
            return null;
          },
          controller: amount,
          keyboardType: TextInputType.number,
          onChanged: (value) {
            callOnChanged();
          },
          decoration: const InputDecoration(
            labelText: 'مبلغ',
          ),
        ),
        if (!widget.hideToggleButtons) ...[
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            expandedInsets: EdgeInsets.zero,
            segments: const [
              ButtonSegment(value: false, label: Text('واریز')),
              ButtonSegment(value: true, label: Text('برداشت')),
            ],
            selected: {negative},
            onSelectionChanged: (selection) => selectNegative(selection.single),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (!states.contains(WidgetState.selected)) return Colors.white;
                return negative
                    ? CashLensTheme.negative
                    : CashLensTheme.positive;
              }),
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? Colors.white
                      : CashLensTheme.ink),
              textStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
                  fontWeight: states.contains(WidgetState.selected)
                      ? FontWeight.w800
                      : FontWeight.w500)),
            ),
          ),
        ],
      ],
    );
  }
}
