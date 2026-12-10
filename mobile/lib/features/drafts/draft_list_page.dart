import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import '../diary/diary_signals.dart';
import 'draft_dialogs.dart';
import 'draft_presentation.dart';
import 'draft_store.dart';
import 'draft_sync_controller.dart';

class DraftListPage extends ConsumerWidget {
  const DraftListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(draftSyncControllerProvider);
    final store = session.store;

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(
        title: const Text('本地草稿'),
        actions: [
          if (session.online)
            IconButton(
              tooltip: '同步草稿',
              onPressed: session.syncing ? null : () => _sync(context, ref),
              icon: session.syncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: LoveDayColors.purple,
                      ),
                    )
                  : const Icon(Icons.sync),
            ),
        ],
      ),
      body: SafeArea(
        child: session.status == DraftAccessStatus.loading
            ? const Center(
                child: CircularProgressIndicator(color: LoveDayColors.purple),
              )
            : store == null
            ? _unavailableView(context, session)
            : _draftList(context, ref, store, session),
      ),
      floatingActionButton: store == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/drafts/new'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('写草稿'),
            ),
    );
  }

  Widget _unavailableView(BuildContext context, DraftSessionState session) {
    final message = session.error ?? '本地草稿已锁定';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => context.pop(),
                child: const Text('返回'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _draftList(
    BuildContext context,
    WidgetRef ref,
    DraftStore store,
    DraftSessionState session,
  ) {
    return StreamBuilder<List<Draft>>(
      stream: store.watchDrafts(),
      builder: (context, draftsSnapshot) {
        if (draftsSnapshot.hasError) {
          return _loadError(context);
        }
        if (!draftsSnapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: LoveDayColors.purple),
          );
        }
        final drafts = draftsSnapshot.data!;
        return StreamBuilder<List<PendingSyncItem>>(
          stream: store.watchPendingSyncItems(),
          builder: (context, pendingSnapshot) {
            if (pendingSnapshot.hasError) {
              return _loadError(context);
            }
            if (!pendingSnapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: LoveDayColors.purple),
              );
            }
            final pendingByDraft = <String, List<PendingSyncItem>>{};
            for (final item in pendingSnapshot.data!) {
              (pendingByDraft[item.draftId] ??= <PendingSyncItem>[]).add(item);
            }
            if (drafts.isEmpty) {
              return _emptyView(context);
            }
            return Column(
              children: [
                if (session.syncing)
                  const LinearProgressIndicator(
                    minHeight: 2,
                    color: LoveDayColors.purple,
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: drafts.length,
                    itemBuilder: (context, index) {
                      final draft = drafts[index];
                      final pending = pendingItemForDraftDisplay(
                        pendingByDraft[draft.id] ?? const <PendingSyncItem>[],
                      );
                      return _draftCard(context, ref, draft, pending);
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _draftCard(
    BuildContext context,
    WidgetRef ref,
    Draft draft,
    PendingSyncItem? pending,
  ) {
    final date = IsoDate.parse(draft.recordDate);
    final statusColor = draftStatusColor(
      pending,
      LoveDayColors.mutedInk,
      LoveDayColors.error,
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: LoveDayColors.warmWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: LoveDayColors.outline.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/drafts/${draft.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draftDisplayTitle(draft),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatChineseDate(date)} · ${draftStatusLabel(pending)}',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: statusColor),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      draftDisplayPreview(draft),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: LoveDayColors.mutedInk,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '删除草稿',
                onPressed: () => _confirmDelete(context, ref, draft),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '没有本地草稿',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => context.push('/drafts/new'),
              child: const Text('写草稿'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadError(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '无法读取本地草稿',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }

  Future<void> _sync(BuildContext context, WidgetRef ref) async {
    try {
      await ref
          .read(draftSyncControllerProvider.notifier)
          .syncNow(manual: true);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法同步，请稍后')));
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Draft draft,
  ) async {
    final store = ref.read(draftSyncControllerProvider).store;
    if (store == null) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    void onDeleteFailure() {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法删除草稿')));
    }

    final deleted = await deleteDraftInteractively(
      context: context,
      epoch: epoch,
      hasUnconfirmed: () => store.hasUnconfirmedPendingForDraft(draft.id),
      delete: (unconfirmedConfirmed) => ref
          .read(draftSyncControllerProvider.notifier)
          .deleteDraft(draft.id, unconfirmedConfirmed: unconfirmedConfirmed),
      isCurrent: () => context.mounted && _isDeleteCurrent(ref, store, epoch),
      onFailure: (_) {
        onDeleteFailure();
      },
    );
    if (deleted && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('草稿已删除')));
    }
  }

  bool _isDeleteCurrent(WidgetRef ref, DraftStore store, int epoch) {
    return epoch == ref.read(diarySessionEpochProvider) &&
        identical(ref.read(draftSyncControllerProvider).store, store);
  }
}
