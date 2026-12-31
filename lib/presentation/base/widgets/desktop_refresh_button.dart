import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A desktop refresh action that also works while a search field has focus.
/// Only the selected page of a PageView and the current route may respond.
class DesktopRefreshButton extends StatefulWidget {
  const DesktopRefreshButton({
    super.key,
    required this.onRefresh,
    this.active = true,
    this.tooltip = 'تازه‌سازی (F5)',
    this.failureMessage = 'تازه‌سازی انجام نشد. دوباره تلاش کنید.',
  });

  final Future<void> Function() onRefresh;
  final bool active;
  final String tooltip;
  final String failureMessage;

  @override
  State<DesktopRefreshButton> createState() => _DesktopRefreshButtonState();
}

class _DesktopRefreshButtonState extends State<DesktopRefreshButton> {
  bool _refreshing = false;

  bool get _desktop => const {
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!_desktop ||
        !widget.active ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.f5 ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _refresh();
    return true;
  }

  Future<void> _refresh() async {
    if (_refreshing || !widget.active) return;
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.failureMessage)),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_desktop) return const SizedBox.shrink();
    return IconButton(
      tooltip: widget.tooltip,
      onPressed: _refreshing || !widget.active ? null : _refresh,
      icon: _refreshing
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.refresh_rounded),
    );
  }
}
