import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A controlled, bounded page navigator using only Flutter widgets.
class PaginationWidget extends StatelessWidget {
  const PaginationWidget({
    super.key,
    required this.total,
    required this.currentPage,
    required this.onPageChanged,
  });

  final int total;
  final int currentPage;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    if (total <= 1) return const SizedBox.shrink();
    final current = currentPage.clamp(1, total);
    final endWindow = math.max(1, total - 2);
    final start = (current - 1).clamp(1, endWindow);
    final end = math.min(total, start + 2);
    final colors = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final format = MaterialLocalizations.of(context).formatDecimal;

    return Semantics(
      container: true,
      label: 'صفحه‌بندی تراکنش‌ها',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              IconButton(
                key: const ValueKey('pagination-previous'),
                tooltip: 'صفحه قبل',
                onPressed: current > 1
                    ? () => onPageChanged(current - 1)
                    : null,
                icon: Icon(
                  rtl ? Icons.keyboard_arrow_right : Icons.keyboard_arrow_left,
                ),
              ),
              for (var page = start; page <= end; page++)
                Semantics(
                  selected: page == current,
                  child: TextButton(
                    key: ValueKey('pagination-page-$page'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: page == current ? colors.primary : null,
                      foregroundColor: page == current
                          ? colors.onPrimary
                          : null,
                    ),
                    onPressed: () {
                      if (page != current) onPageChanged(page);
                    },
                    child: Text(format(page)),
                  ),
                ),
              IconButton(
                key: const ValueKey('pagination-next'),
                tooltip: 'صفحه بعد',
                onPressed: current < total
                    ? () => onPageChanged(current + 1)
                    : null,
                icon: Icon(
                  rtl ? Icons.keyboard_arrow_left : Icons.keyboard_arrow_right,
                ),
              ),
            ],
          ),
          TextButton.icon(
            key: const ValueKey('pagination-jump'),
            icon: const Icon(Icons.find_in_page_outlined),
            label: Text('صفحه ${format(current)} از ${format(total)}'),
            onPressed: () async {
              final selected = await showDialog<int>(
                context: context,
                builder: (_) => _PageJumpDialog(total: total, current: current),
              );
              if (context.mounted &&
                  selected != null &&
                  selected != current &&
                  selected >= 1 &&
                  selected <= total) {
                onPageChanged(selected);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _PageJumpDialog extends StatefulWidget {
  const _PageJumpDialog({required this.total, required this.current});
  final int total;
  final int current;

  @override
  State<_PageJumpDialog> createState() => _PageJumpDialogState();
}

class _PageJumpDialogState extends State<_PageJumpDialog> {
  final _form = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.current.toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? _page(String text) {
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      text = text.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
    }
    return int.tryParse(text.trim());
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _page(_controller.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('رفتن به صفحه'),
      content: Form(
        key: _form,
        child: TextFormField(
          key: const ValueKey('pagination-jump-input'),
          controller: _controller,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩]')),
          ],
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'شماره صفحه (۱ تا ${widget.total})',
          ),
          validator: (value) {
            final page = _page(value ?? '');
            return page == null || page < 1 || page > widget.total
                ? 'شماره صفحه معتبر نیست.'
                : null;
          },
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('لغو'),
        ),
        FilledButton(onPressed: _submit, child: const Text('برو')),
      ],
    );
  }
}
