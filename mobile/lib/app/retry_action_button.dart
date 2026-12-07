import 'dart:async';

import 'package:material_ui/material_ui.dart';

class RetryActionButton extends StatefulWidget {
  const RetryActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.retryAfterSeconds,
    this.retryAfterGeneration,
    this.primary = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final int? retryAfterSeconds;
  final int? retryAfterGeneration;
  final bool primary;
  final bool busy;

  @override
  State<RetryActionButton> createState() => _RetryActionButtonState();
}

class _RetryActionButtonState extends State<RetryActionButton> {
  Timer? _timer;
  DateTime? _blockedUntil;

  bool get _isBlocked {
    final blockedUntil = _blockedUntil;
    return blockedUntil != null && DateTime.now().isBefore(blockedUntil);
  }

  @override
  void initState() {
    super.initState();
    _applyRetryAfter(widget.retryAfterSeconds);
  }

  @override
  void didUpdateWidget(RetryActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.retryAfterSeconds != widget.retryAfterSeconds ||
        oldWidget.retryAfterGeneration != widget.retryAfterGeneration) {
      _applyRetryAfter(widget.retryAfterSeconds);
    }
  }

  void _applyRetryAfter(int? seconds) {
    _timer?.cancel();
    _timer = null;
    if (seconds == null || seconds <= 0) {
      _blockedUntil = null;
      return;
    }
    _blockedUntil = DateTime.now().add(Duration(seconds: seconds));
    _timer = Timer(Duration(seconds: seconds), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _blockedUntil = null;
        _timer = null;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed != null && !widget.busy && !_isBlocked
        ? widget.onPressed
        : null;
    final child = widget.busy
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: widget.primary
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.primary,
            ),
          )
        : Text(widget.label);
    if (widget.primary) {
      return FilledButton(onPressed: onPressed, child: child);
    }
    return TextButton(onPressed: onPressed, child: child);
  }
}
