import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import 'draft_store.dart';

String draftDisplayTitle(Draft draft) {
  return draft.title.isEmpty ? '无标题' : draft.title;
}

String draftDisplayPreview(Draft draft) {
  final text = draft.body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) {
    return '空白草稿';
  }
  return text;
}

String draftStatusLabel(PendingSyncItem? item) {
  if (item == null) {
    return '草稿已保存';
  }
  return switch (item.status) {
    DraftSyncStatus.queued => '等待同步',
    DraftSyncStatus.sending => '正在同步',
    DraftSyncStatus.waiting => '等待重试',
    DraftSyncStatus.uncertain => '保存结果未确认',
    DraftSyncStatus.conflict => '需要核对最新版本',
    DraftSyncStatus.blocked => '无法同步',
    DraftSyncStatus.needsReview => '需要人工核对',
  };
}

Color draftStatusColor(PendingSyncItem? item, Color normal, Color error) {
  if (item == null) {
    return normal;
  }
  return switch (item.status) {
    DraftSyncStatus.queued ||
    DraftSyncStatus.sending ||
    DraftSyncStatus.waiting => normal,
    DraftSyncStatus.uncertain ||
    DraftSyncStatus.conflict ||
    DraftSyncStatus.blocked ||
    DraftSyncStatus.needsReview => error,
  };
}

/// 跳转本地草稿列表的入口按钮。
class LocalDraftsButton extends StatelessWidget {
  const LocalDraftsButton({super.key, this.label = '本地草稿'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => context.push('/drafts'),
      child: Text(label),
    );
  }
}

/// 日记/草稿编辑器共用的「归属 + 记录日期」卡片。
class DraftOwnershipCard extends StatelessWidget {
  const DraftOwnershipCard({
    super.key,
    required this.recordDate,
    required this.onPickDate,
    this.ownershipLabel = '归属：个人本 · 仅自己可见',
  });

  final IsoDate? recordDate;
  final VoidCallback? onPickDate;
  final String ownershipLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: LoveDayColors.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: LoveDayColors.outline.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ownershipLabel,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                recordDate == null
                    ? '记录日期'
                    : '记录日期：${formatChineseDate(recordDate!)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              TextButton(onPressed: onPickDate, child: const Text('选择日期')),
            ],
          ),
        ],
      ),
    );
  }
}

/// 日记/草稿编辑器共用的标题与正文输入区。
class DraftEditorFields extends StatelessWidget {
  const DraftEditorFields({
    super.key,
    required this.titleController,
    required this.bodyController,
    required this.enabled,
  });

  final TextEditingController titleController;
  final TextEditingController bodyController;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: titleController,
          enabled: enabled,
          maxLines: 1,
          textInputAction: TextInputAction.next,
          inputFormatters: [LengthLimitingTextInputFormatter(120)],
          decoration: const InputDecoration(hintText: '输入标题'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: bodyController,
          enabled: enabled,
          minLines: 12,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          textAlignVertical: TextAlignVertical.top,
          inputFormatters: [LengthLimitingTextInputFormatter(20000)],
          decoration: const InputDecoration(
            hintText: '输入正文',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}

/// 待同步项状态卡：状态文案 + 按状态给出的操作按钮。
class DraftPendingStatusCard extends StatelessWidget {
  const DraftPendingStatusCard({
    super.key,
    required this.pending,
    required this.online,
    required this.enabled,
    required this.onRetry,
    required this.onMarkWritten,
    this.onConflictReview,
  });

  final PendingSyncItem pending;
  final bool online;
  final bool enabled;
  final void Function(PendingSyncItem pending) onRetry;
  final void Function(PendingSyncItem pending) onMarkWritten;

  /// conflict 状态的附加操作（草稿编辑器提供「核对最新版本」）。
  final VoidCallback? onConflictReview;

  @override
  Widget build(BuildContext context) {
    final color = draftStatusColor(
      pending,
      LoveDayColors.mutedInk,
      LoveDayColors.error,
    );
    final actions = <Widget>[];
    void statusAction(String label, VoidCallback action) {
      actions.add(
        TextButton(onPressed: enabled ? action : null, child: Text(label)),
      );
    }

    switch (pending.status) {
      case DraftSyncStatus.queued:
      case DraftSyncStatus.sending:
        break;
      case DraftSyncStatus.waiting:
        final next = pending.nextAttemptAt;
        if (online && (next == null || !next.isAfter(DateTime.now().toUtc()))) {
          statusAction('重试', () => onRetry(pending));
        }
      case DraftSyncStatus.uncertain:
        if (online) {
          statusAction('重试', () => onRetry(pending));
        }
        statusAction('标记已写入', () => onMarkWritten(pending));
      case DraftSyncStatus.conflict:
        if (onConflictReview != null) {
          statusAction('核对最新版本', onConflictReview!);
        }
      case DraftSyncStatus.blocked:
        if (online) {
          statusAction('重试', () => onRetry(pending));
        }
      case DraftSyncStatus.needsReview:
        statusAction('标记已写入', () => onMarkWritten(pending));
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: LoveDayColors.purple.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            draftStatusLabel(pending),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
          if (actions.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 4, children: actions),
        ],
      ),
    );
  }
}

/// 红色错误提示横幅。
class DraftMessageBanner extends StatelessWidget {
  const DraftMessageBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: LoveDayColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: const TextStyle(color: LoveDayColors.error),
        ),
      ),
    );
  }
}

/// 帧回调中弹出当前路由；[isMounted] 在回调时读取，避免跨异步持有旧值。
void popAfterFrameIfCurrent(BuildContext context, bool Function() isMounted) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!isMounted()) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) {
      context.pop();
    }
  });
}
