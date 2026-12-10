import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../diary/diary_signals.dart';
import 'draft_models.dart';

const String draftDeleteWarning = '删除后无法恢复。';
const String draftUnconfirmedDeleteWarning = '保存结果尚未确认，服务器可能已有这篇日记。';

Future<T?> showDraftSessionDialog<T>({
  required BuildContext context,
  required int epoch,
  required WidgetBuilder builder,
}) {
  return showDialog<T>(
    context: context,
    builder: (dialogContext) => _DraftSessionDialogGuard(
      epoch: epoch,
      child: Builder(builder: builder),
    ),
  );
}

Widget discardChangesConfirmation(BuildContext context) {
  return AlertDialog(
    title: const Text('放弃未保存的修改？'),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('继续编辑'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('放弃'),
      ),
    ],
  );
}

Widget reloadLatestConfirmation(BuildContext context) {
  return AlertDialog(
    title: const Text('重新加载最新内容？'),
    content: const Text('当前输入将被替换。'),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('重新加载'),
      ),
    ],
  );
}

Widget markWrittenConfirmation(BuildContext context) {
  return AlertDialog(
    title: const Text('标记为已写入？'),
    content: const Text('请先在时间线确认这篇日记。'),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('确认'),
      ),
    ],
  );
}

Widget draftDeleteConfirmation(BuildContext context, String warning) {
  return AlertDialog(
    title: const Text('删除这份草稿？'),
    content: Text(warning),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('取消'),
      ),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: LoveDayColors.error),
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('删除'),
      ),
    ],
  );
}

Future<bool> confirmDraftDelete(
  BuildContext context, {
  required int epoch,
  required String warning,
}) async {
  final confirmed = await showDraftSessionDialog<bool>(
    context: context,
    epoch: epoch,
    builder: (context) => draftDeleteConfirmation(context, warning),
  );
  return confirmed ?? false;
}

/// 两段式删除草稿：查未确认项→确认→删除→必要时再次确认。
/// 返回是否已删除；失败时通过 [onFailure] 提示。
Future<bool> deleteDraftInteractively({
  required BuildContext context,
  required int epoch,
  required Future<bool> Function() hasUnconfirmed,
  required Future<DraftDeleteOutcome> Function(bool unconfirmedConfirmed)
  delete,
  required bool Function() isCurrent,
  required void Function(String message) onFailure,
}) async {
  bool warned;
  try {
    warned = await hasUnconfirmed();
  } on Object {
    if (isCurrent()) {
      onFailure('无法删除草稿');
    }
    return false;
  }
  if (!context.mounted || !isCurrent()) {
    return false;
  }
  final confirmed = await confirmDraftDelete(
    context,
    epoch: epoch,
    warning: warned ? draftUnconfirmedDeleteWarning : draftDeleteWarning,
  );
  if (!confirmed) {
    return false;
  }
  if (!isCurrent()) {
    return false;
  }
  try {
    var outcome = await delete(warned);
    if (!isCurrent()) {
      return false;
    }
    if (outcome == DraftDeleteOutcome.needsConfirmation) {
      if (!context.mounted) {
        return false;
      }
      final warnedConfirmed = await confirmDraftDelete(
        context,
        epoch: epoch,
        warning: draftUnconfirmedDeleteWarning,
      );
      if (!warnedConfirmed) {
        return false;
      }
      if (!isCurrent()) {
        return false;
      }
      outcome = await delete(true);
      if (!isCurrent()) {
        return false;
      }
    }
    return outcome == DraftDeleteOutcome.deleted;
  } on Object {
    if (isCurrent()) {
      onFailure('无法删除草稿');
    }
    return false;
  }
}

class _DraftSessionDialogGuard extends ConsumerWidget {
  const _DraftSessionDialogGuard({required this.epoch, required this.child});

  final int epoch;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(diarySessionEpochProvider) == epoch) {
      return child;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
    });
    return const SizedBox.shrink();
  }
}
