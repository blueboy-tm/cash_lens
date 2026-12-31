import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Mirrors the resolved Flutter theme into the desktop window decorations.
/// The operating system's global appearance is never changed.
class WorkspaceWindowAppearance extends StatefulWidget {
  const WorkspaceWindowAppearance({super.key, required this.child});
  final Widget child;

  static const channel = MethodChannel('cash_lens/window_appearance');

  @override
  State<WorkspaceWindowAppearance> createState() =>
      _WorkspaceWindowAppearanceState();
}

class _WorkspaceWindowAppearanceState extends State<WorkspaceWindowAppearance> {
  bool? _lastDark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isLinux && !Platform.isWindows) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_lastDark == dark) return;
    _lastDark = dark;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _lastDark != dark) return;
      try {
        await WorkspaceWindowAppearance.channel.invokeMethod<void>(
          'setDarkMode',
          dark,
        );
      } on MissingPluginException {
        // Old native runners (and widget tests) can still render the theme.
      } on PlatformException {
        // The desktop compositor may not support a per-window appearance.
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
