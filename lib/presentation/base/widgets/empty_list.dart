import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:flutter/material.dart';

/// Shared lightweight empty-state, with an optional next action.
class EmptyList extends StatelessWidget {
  const EmptyList(this.text,
      {super.key,
      this.description,
      this.action,
      this.icon = Icons.inbox_outlined});
  final String text;
  final String? description;
  final Widget? action;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
              child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: CashLensTheme.card(radius: 22),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                            color: CashLensTheme.tint,
                            borderRadius: BorderRadius.circular(22)),
                        child:
                            Icon(icon, size: 38, color: CashLensTheme.accent)),
                    const SizedBox(height: 18),
                    Text(text,
                        textAlign: TextAlign.center,
                        style: theme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    if (description != null) ...[
                      const SizedBox(height: 8),
                      Text(description!,
                          textAlign: TextAlign.center,
                          style: theme.bodyMedium?.copyWith(
                              color: CashLensTheme.muted, height: 1.7))
                    ],
                    if (action != null) ...[
                      const SizedBox(height: 18),
                      action!
                    ],
                  ])),
            )));
  }
}
