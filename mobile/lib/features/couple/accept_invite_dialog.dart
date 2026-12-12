import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_models.dart';
import '../diary/diary_signals.dart';
import 'couple_repository.dart';
import 'couple_requests.dart';

class AcceptInviteDialog extends ConsumerStatefulWidget {
  const AcceptInviteDialog({super.key});

  @override
  ConsumerState<AcceptInviteDialog> createState() => _AcceptInviteDialogState();
}

class _AcceptInviteDialogState extends ConsumerState<AcceptInviteDialog> {
  static final RegExp _inviteCodePattern = RegExp(r'^[A-Za-z0-9_-]+$');

  final TextEditingController _controller = TextEditingController();

  bool _submitting = false;
  CoupleIdempotencyKey? _key;
  String? _keyCode;
  String? _error;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;
  DateTime? _retryBlockedUntil;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) {
        Navigator.of(context).pop();
      }
    });
    final dialog = AlertDialog(
      title: const Text('接受邀请'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            enabled: !_submitting,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: '输入邀请码'),
            onSubmitted: (_) => _accept(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: const TextStyle(color: LoveDayColors.error),
              ),
            ),
          ],
          const SizedBox(height: 12),
          RetryActionButton(
            label: '接受',
            primary: true,
            busy: _submitting,
            retryAfterSeconds: _retryAfterSeconds,
            retryAfterGeneration: _retryAfterGeneration,
            onPressed: _submitting ? null : _accept,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
    return PopScope(canPop: !_submitting, child: dialog);
  }

  Future<void> _accept() async {
    if (_submitting) {
      return;
    }
    final retryBlockedUntil = _retryBlockedUntil;
    if (retryBlockedUntil != null &&
        DateTime.now().isBefore(retryBlockedUntil)) {
      return;
    }
    final code = _controller.text.trim();
    if (code.length < 16 ||
        code.length > 128 ||
        !_inviteCodePattern.hasMatch(code)) {
      setState(() {
        _error = '请输入有效邀请码';
        _retryAfterSeconds = null;
      });
      return;
    }
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    if (_key == null || _keyCode != code) {
      _key = CoupleIdempotencyKey.generate();
      _keyCode = code;
    }
    final key = _key!;
    setState(() {
      _submitting = true;
      _error = null;
      _retryAfterSeconds = null;
    });

    try {
      final notebook = await ref
          .read(coupleRepositoryProvider)
          .acceptInvitation(inviteCode: code, idempotencyKey: key);
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      Navigator.of(context).pop<Notebook>(notebook);
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _handleError(error);
    }
  }

  void _handleError(ApiException error) {
    var message = error.message;
    var keepKey = false;
    switch (error.code) {
      case ApiErrorCode.notFound:
        message = '邀请码无效或已过期';
      case ApiErrorCode.activeCoupleNotebookExists:
        message = '已有情侣本，请先解绑';
      case ApiErrorCode.idempotencyConflict:
        message = '请求状态已变化，请重试';
      case ApiErrorCode.validation:
        message = '请检查邀请码';
      case ApiErrorCode.network:
        message = '网络不可用，接受结果未确认，请重试';
        keepKey = true;
      case ApiErrorCode.internalError:
        message = '服务异常，接受结果未确认，请重试';
        keepKey = true;
      case ApiErrorCode.rateLimited:
      case ApiErrorCode.serviceUnavailable:
        keepKey = true;
    }
    if (!keepKey) {
      _key = null;
      _keyCode = null;
    }
    final retryAfterSeconds = error.retryAfterSeconds;
    setState(() {
      _submitting = false;
      _error = message;
      _retryAfterSeconds = retryAfterSeconds;
      _retryBlockedUntil = retryAfterSeconds == null
          ? null
          : DateTime.now().add(Duration(seconds: retryAfterSeconds));
      if (retryAfterSeconds != null) {
        _retryAfterGeneration++;
      }
    });
  }
}
