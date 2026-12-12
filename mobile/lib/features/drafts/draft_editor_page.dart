import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import '../diary/diary_month_grid.dart';
import '../diary/diary_repository.dart';
import '../diary/diary_signals.dart';
import 'draft_dialogs.dart';
import 'draft_models.dart';
import 'draft_presentation.dart';
import 'draft_store.dart';
import 'draft_sync_controller.dart';

enum _ConflictChoice { keepLocal, useServer }

class DraftEditorPage extends ConsumerStatefulWidget {
  const DraftEditorPage({super.key, this.draftId, this.initialDate});

  final String? draftId;
  final IsoDate? initialDate;

  @override
  ConsumerState<DraftEditorPage> createState() => _DraftEditorPageState();
}

class _DraftEditorPageState extends ConsumerState<DraftEditorPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();

  bool _loading = true;
  String? _loadError;
  int _requestGeneration = 0;

  String? _draftId;
  String? _notebookId;
  String? _entryId;
  int? _version;
  IsoDate? _recordDate;
  IsoDate? _originalRecordDate;
  String _originalTitle = '';
  String _originalBody = '';
  bool _dirty = false;
  bool _suppressTextChanges = false;

  bool _saving = false;
  bool _reviewing = false;
  bool _allowPop = false;
  String? _message;
  PendingSyncItem? _pending;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_handleTextChanged);
    _bodyController.addListener(_handleTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<DraftStore?>(
      draftSyncControllerProvider.select((session) => session.store),
      (previous, next) {
        if (previous == next || !mounted) {
          return;
        }
        _load();
      },
    );
    ref.listen<DraftSessionState>(draftSyncControllerProvider, (
      previous,
      next,
    ) {
      if (previous?.syncing != true ||
          next.syncing ||
          _saving ||
          _reviewing ||
          !mounted) {
        return;
      }
      _handleSyncFinished();
    });
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !_reviewing || !mounted) {
        return;
      }
      setState(() {
        _reviewing = false;
        _message = null;
      });
    });

    if (_loading) {
      return Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(title: Text(_pageTitle)),
        body: SafeArea(
          child: Center(
            child: Semantics(
              label: '正在加载草稿',
              child: const CircularProgressIndicator(
                color: LoveDayColors.purple,
              ),
            ),
          ),
        ),
      );
    }

    if (_loadError != null) {
      return _loadErrorScaffold();
    }

    final session = ref.watch(draftSyncControllerProvider);
    return PopScope(
      canPop: !_saving && !_reviewing && (!_dirty || _allowPop),
      onPopInvokedWithResult: _handlePopInvoked,
      child: Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(
          title: Text(_pageTitle),
          actions: [
            if (_draftId != null)
              IconButton(
                tooltip: '删除草稿',
                onPressed: _saving || _reviewing ? null : _deleteDraft,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (session.syncing || _saving || _reviewing)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: LoveDayColors.purple,
                ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DraftOwnershipCard(
                        recordDate: _recordDate,
                        onPickDate: _saving || _reviewing ? null : _pickDate,
                      ),
                      if (_pending != null) ...[
                        const SizedBox(height: 12),
                        DraftPendingStatusCard(
                          pending: _pending!,
                          online: session.online,
                          enabled: !_saving && !_reviewing,
                          onRetry: _retry,
                          onMarkWritten: _markWritten,
                          onConflictReview: _reviewLatest,
                        ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        DraftMessageBanner(message: _message!),
                      ],
                      const SizedBox(height: 16),
                      DraftEditorFields(
                        titleController: _titleController,
                        bodyController: _bodyController,
                        enabled: !_saving && !_reviewing,
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: RetryActionButton(
                    label: '保存草稿',
                    primary: true,
                    busy: _saving,
                    onPressed: _reviewing ? null : _save,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _pageTitle {
    return widget.draftId == null && _draftId == null ? '写草稿' : '编辑草稿';
  }

  Widget _loadErrorScaffold() {
    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: Text(_pageTitle)),
      body: SafeArea(
        child: Center(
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
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 20),
                  RetryActionButton(
                    label: '重试',
                    primary: true,
                    onPressed: _load,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('返回'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _load() async {
    final generation = ++_requestGeneration;
    final session = ref.read(draftSyncControllerProvider);
    final store = session.store;
    setState(() {
      _loading = true;
      _loadError = null;
      _message = null;
      _saving = false;
      _reviewing = false;
    });
    if (store == null) {
      if (!isDraftRequestCurrent(
        ref,
        mounted: mounted,
        generation: generation,
        expectedGeneration: _requestGeneration,
      )) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = session.error ?? '本地草稿已锁定';
      });
      return;
    }

    try {
      final draftId = widget.draftId;
      if (draftId != null) {
        final draft = await store.findDraft(draftId);
        if (!_isCurrent(generation, store)) {
          return;
        }
        if (draft == null) {
          setState(() {
            _loading = false;
            _loadError = '草稿不存在';
          });
          return;
        }
        final personalNotebookId = await store.readLastPersonalNotebookId();
        if (!_isCurrent(generation, store)) {
          return;
        }
        if (personalNotebookId != null &&
            personalNotebookId != draft.notebookId) {
          setState(() {
            _loading = false;
            _loadError = '草稿不存在';
          });
          return;
        }
        final pending = await store.findLatestPendingItemForDraft(draft.id);
        if (!_isCurrent(generation, store)) {
          return;
        }
        _applyDraft(draft);
        setState(() {
          _pending = pending;
          _loading = false;
        });
        return;
      }

      String? notebookId = await store.readLastPersonalNotebookId();
      if (!_isCurrent(generation, store)) {
        return;
      }
      if (notebookId == null && session.online) {
        try {
          final notebook = await ref
              .read(personalDiaryRepositoryProvider)
              .findActivePersonalNotebook();
          notebookId = notebook.id;
          await store.saveLastPersonalNotebookId(notebookId);
        } on Object {
          notebookId = null;
        }
        if (!_isCurrent(generation, store)) {
          return;
        }
      }
      if (notebookId == null) {
        setState(() {
          _loading = false;
          _loadError = '请先联网打开个人日记';
        });
        return;
      }
      final recordDate = widget.initialDate ?? todayIsoDate();
      _setControllerTexts('', '');
      setState(() {
        _draftId = null;
        _notebookId = notebookId;
        _entryId = null;
        _version = null;
        _recordDate = recordDate;
        _originalRecordDate = recordDate;
        _originalTitle = '';
        _originalBody = '';
        _dirty = false;
        _allowPop = false;
        _pending = null;
        _loading = false;
      });
    } on DraftStoreException catch (error) {
      if (!isDraftRequestCurrent(
        ref,
        mounted: mounted,
        generation: generation,
        expectedGeneration: _requestGeneration,
      )) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = draftStoreErrorMessage(error);
      });
    } on FormatException {
      if (!isDraftRequestCurrent(
        ref,
        mounted: mounted,
        generation: generation,
        expectedGeneration: _requestGeneration,
      )) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = '草稿数据异常';
      });
    }
  }

  bool _isCurrent(int generation, DraftStore store) {
    return isDraftRequestCurrent(
      ref,
      mounted: mounted,
      generation: generation,
      expectedGeneration: _requestGeneration,
      store: store,
    );
  }

  bool _isAccessCurrent(int generation, DraftStore store, int epoch) {
    return isDraftRequestCurrent(
      ref,
      mounted: mounted,
      generation: generation,
      expectedGeneration: _requestGeneration,
      epoch: epoch,
      store: store,
    );
  }

  void _applyDraft(Draft draft) {
    _setControllerTexts(draft.title, draft.body);
    final recordDate = IsoDate.parse(draft.recordDate);
    setState(() {
      _draftId = draft.id;
      _notebookId = draft.notebookId;
      _entryId = draft.entryId;
      _version = draft.baseVersion;
      _recordDate = recordDate;
      _originalRecordDate = recordDate;
      _originalTitle = draft.title;
      _originalBody = draft.body;
      _dirty = false;
      _allowPop = false;
    });
  }

  void _setControllerTexts(String title, String body) {
    _suppressTextChanges = true;
    _titleController.value = TextEditingValue(
      text: title,
      selection: TextSelection.collapsed(offset: title.length),
    );
    _bodyController.value = TextEditingValue(
      text: body,
      selection: TextSelection.collapsed(offset: body.length),
    );
    _suppressTextChanges = false;
  }

  void _handleTextChanged() {
    if (_suppressTextChanges) {
      return;
    }
    final dirty = _computeDirty();
    if (dirty != _dirty) {
      setState(() {
        _dirty = dirty;
      });
    }
  }

  bool _computeDirty() {
    return _titleController.text != _originalTitle ||
        _bodyController.text != _originalBody ||
        _recordDate?.value != _originalRecordDate?.value;
  }

  Future<void> _pickDate() async {
    final current = _recordDate;
    if (current == null || _saving) {
      return;
    }
    final picked = await showDialog<IsoDate>(
      context: context,
      builder: (context) => DiaryDatePickerDialog(initialDate: current),
    );
    if (!mounted || picked == null) {
      return;
    }
    setState(() {
      _recordDate = picked;
      _dirty = _computeDirty();
    });
  }

  Future<void> _save() async {
    if (_saving || _reviewing) {
      return;
    }
    final store = ref.read(draftSyncControllerProvider).store;
    final notebookId = _notebookId;
    final recordDate = _recordDate;
    final entryId = _entryId;
    if (store == null || notebookId == null || recordDate == null) {
      return;
    }
    final generation = _requestGeneration;
    final body = _bodyController.text;
    if (body.trim().isEmpty) {
      setState(() {
        _message = '请填写正文';
      });
      return;
    }
    final title = _titleController.text;

    setState(() {
      _saving = true;
      _message = null;
    });

    final outcome = await ref
        .read(draftSyncControllerProvider.notifier)
        .saveEntryViaDraft(
          draftId: _draftId,
          notebookId: notebookId,
          recordDate: recordDate,
          title: title,
          body: body,
          entryId: entryId,
          version: _version,
          isCurrent: () => _isCurrent(generation, store),
          onSaved: (result) {
            setState(() {
              _draftId = result.draft.id;
              _version = result.draft.baseVersion;
              _originalRecordDate = recordDate;
              _originalTitle = title;
              _originalBody = body;
              _dirty = false;
              _allowPop = true;
              _pending = result.pendingItem;
              _message = null;
            });
            if (!mounted) {
              return;
            }
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('草稿已保存')));
          },
        );
    if (outcome == null) {
      return;
    }
    switch (outcome) {
      case DraftSaveSynced():
        setState(() {
          _saving = false;
          _pending = null;
          _allowPop = true;
        });
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(entryId == null ? '日记已保存' : '日记已更新')),
        );
        _popAfterFrameIfCurrent();
      case DraftSaveStillPending(:final draft, :final pending):
        setState(() {
          _saving = false;
          _pending = pending;
          _version = draft.baseVersion;
        });
      case DraftSaveOffline():
        if (mounted) {
          setState(() {
            _saving = false;
          });
        }
      case DraftSaveMessage(:final message):
        _setSaveFailure(message);
    }
  }

  void _setSaveFailure(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _message = message;
    });
  }

  Future<void> _reviewLatest() async {
    final entryId = _entryId;
    final notebookId = _notebookId;
    final session = ref.read(draftSyncControllerProvider);
    final store = session.store;
    final generation = _requestGeneration;
    final epoch = ref.read(diarySessionEpochProvider);
    if (entryId == null || notebookId == null || store == null) {
      return;
    }
    if (!session.online) {
      setState(() {
        _message = '联网并登录后可核对';
      });
      return;
    }
    setState(() {
      _reviewing = true;
      _message = null;
    });
    try {
      final latest = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      if (!mounted) {
        return;
      }
      if (latest.notebookId != notebookId) {
        setState(() {
          _reviewing = false;
          _message = '日记已不可访问';
        });
        return;
      }
      final choice = await showDraftSessionDialog<_ConflictChoice>(
        context: context,
        epoch: epoch,
        builder: (context) => AlertDialog(
          title: const Text('服务器最新内容'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatChineseDate(latest.recordDate)}${latest.title.isEmpty ? '' : ' · ${latest.title}'}',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: LoveDayColors.mutedInk),
                ),
                const SizedBox(height: 8),
                SelectableText(latest.body),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(_ConflictChoice.useServer),
              child: const Text('使用最新内容'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(_ConflictChoice.keepLocal),
              child: const Text('保留我的修改'),
            ),
          ],
        ),
      );
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      if (!mounted) {
        return;
      }
      if (choice == _ConflictChoice.keepLocal) {
        await _rebaseTo(
          latest,
          store: store,
          generation: generation,
          epoch: epoch,
        );
      } else if (choice == _ConflictChoice.useServer) {
        await _useServer(
          latest,
          store: store,
          generation: generation,
          epoch: epoch,
        );
      }
      if (_isAccessCurrent(generation, store, epoch)) {
        setState(() {
          _reviewing = false;
        });
      }
    } on ApiException catch (error) {
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      setState(() {
        _reviewing = false;
        _message = error.message;
      });
    } on Object {
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      setState(() {
        _reviewing = false;
        _message = '无法核对，请稍后';
      });
    }
  }

  Future<void> _rebaseTo(
    Entry latest, {
    required DraftStore store,
    required int generation,
    required int epoch,
  }) async {
    final draftId = _draftId;
    final notebookId = _notebookId;
    final recordDate = _recordDate;
    if (draftId == null || notebookId == null || recordDate == null) {
      return;
    }
    if (!_isAccessCurrent(generation, store, epoch)) {
      return;
    }
    final title = _titleController.text;
    final body = _bodyController.text;
    try {
      final result = await store.saveDraft(
        draftId: draftId,
        notebookId: notebookId,
        recordDate: recordDate,
        title: title,
        body: body,
        entryId: _entryId,
        baseVersion: latest.version,
      );
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      setState(() {
        _draftId = result.draft.id;
        _version = latest.version;
        _pending = result.pendingItem;
        _message = null;
        _originalRecordDate = recordDate;
        _originalTitle = title;
        _originalBody = body;
        _dirty = false;
        _allowPop = true;
      });
      await ref
          .read(draftSyncControllerProvider.notifier)
          .syncNow(manual: true);
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      final (remaining, pending) = await store.readDraftWithLatestPending(
        result.draft.id,
      );
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      setState(() {
        _pending = pending;
        if (remaining != null) {
          _version = remaining.baseVersion;
        }
      });
      if (remaining == null) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日记已更新')));
        _popAfterFrameIfCurrent();
      }
    } on DraftStoreException catch (error) {
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      _setSaveFailure(draftStoreErrorMessage(error));
    }
  }

  Future<void> _useServer(
    Entry latest, {
    required DraftStore store,
    required int generation,
    required int epoch,
  }) async {
    final draftId = _draftId;
    if (!_isAccessCurrent(generation, store, epoch)) {
      return;
    }
    if (draftId != null) {
      try {
        await store.deleteDraft(draftId);
      } on DraftNotFoundException {
        // The draft is already gone.
      }
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
    }
    if (!mounted) {
      return;
    }
    _setControllerTexts(latest.title, latest.body);
    setState(() {
      _draftId = null;
      _notebookId = latest.notebookId;
      _entryId = latest.id;
      _version = latest.version;
      _recordDate = latest.recordDate;
      _originalRecordDate = latest.recordDate;
      _originalTitle = latest.title;
      _originalBody = latest.body;
      _dirty = false;
      _allowPop = false;
      _pending = null;
      _message = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已使用服务器内容')));
  }

  Future<void> _retry(PendingSyncItem pending) async {
    try {
      await ref
          .read(draftSyncControllerProvider.notifier)
          .retryPendingItem(pending.id);
      final store = ref.read(draftSyncControllerProvider).store;
      final draftId = _draftId;
      if (store == null || draftId == null) {
        return;
      }
      final (draft, latestPending) = await store.readDraftWithLatestPending(
        draftId,
      );
      if (!mounted ||
          !identical(ref.read(draftSyncControllerProvider).store, store)) {
        return;
      }
      setState(() {
        _pending = latestPending;
        if (draft != null) {
          _version = draft.baseVersion;
        }
      });
      if (draft == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日记已保存')));
        _popAfterFrameIfCurrent();
      }
    } on Object {
      _setSaveFailure('无法重试，请稍后');
    }
  }

  Future<void> _markWritten(PendingSyncItem pending) async {
    final draftId = _draftId;
    final session = ref.read(draftSyncControllerProvider);
    final store = session.store;
    final generation = _requestGeneration;
    final epoch = ref.read(diarySessionEpochProvider);
    if (draftId == null || store == null) {
      return;
    }
    final confirmed = await showDraftSessionDialog<bool>(
      context: context,
      epoch: epoch,
      builder: markWrittenConfirmation,
    );
    if (confirmed != true || !_isAccessCurrent(generation, store, epoch)) {
      return;
    }
    try {
      await ref
          .read(draftSyncControllerProvider.notifier)
          .markWritten(
            draftId: draftId,
            pendingItemId: pending.id,
            draftRevision: pending.draftRevision,
          );
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      final (draft, latestPending) = await store.readDraftWithLatestPending(
        draftId,
      );
      if (!_isAccessCurrent(generation, store, epoch)) {
        return;
      }
      if (draft == null) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已标记')));
        _popAfterFrameIfCurrent();
      } else {
        setState(() {
          _pending = latestPending;
          _version = draft.baseVersion;
        });
      }
    } on Object {
      if (_isAccessCurrent(generation, store, epoch)) {
        _setSaveFailure('无法标记，请稍后');
      }
    }
  }

  Future<void> _handleSyncFinished() async {
    final store = ref.read(draftSyncControllerProvider).store;
    final draftId = _draftId;
    if (store == null || draftId == null) {
      return;
    }
    Draft? draft;
    PendingSyncItem? pending;
    try {
      (draft, pending) = await store.readDraftWithLatestPending(draftId);
    } on DraftStoreException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _message = draftStoreErrorMessage(error);
      });
      return;
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() {
        _message = '草稿状态刷新失败，请稍后重试';
      });
      return;
    }
    if (!mounted ||
        !identical(ref.read(draftSyncControllerProvider).store, store)) {
      return;
    }
    if (draft == null) {
      if (_dirty) {
        setState(() {
          _pending = null;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('草稿已同步，当前修改未保存')));
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('日记已保存')));
      setState(() {
        _pending = null;
        _allowPop = true;
      });
      _popAfterFrameIfCurrent();
      return;
    }
    setState(() {
      _pending = pending;
      _version = draft!.baseVersion;
    });
  }

  Future<void> _deleteDraft() async {
    final draftId = _draftId;
    if (draftId == null || _saving || _reviewing) {
      return;
    }
    final session = ref.read(draftSyncControllerProvider);
    final store = session.store;
    if (store == null) {
      return;
    }
    final generation = _requestGeneration;
    final epoch = ref.read(diarySessionEpochProvider);
    final deleted = await deleteDraftInteractively(
      context: context,
      epoch: epoch,
      hasUnconfirmed: () => store.hasUnconfirmedPendingForDraft(draftId),
      delete: (unconfirmedConfirmed) => ref
          .read(draftSyncControllerProvider.notifier)
          .deleteDraft(draftId, unconfirmedConfirmed: unconfirmedConfirmed),
      isCurrent: () => _isAccessCurrent(generation, store, epoch),
      onFailure: _setSaveFailure,
    );
    if (!deleted) {
      return;
    }
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('草稿已删除')));
    setState(() {
      _allowPop = true;
      _dirty = false;
    });
    _popAfterFrameIfCurrent();
  }

  void _handlePopInvoked(bool didPop, Object? result) {
    if (didPop) {
      return;
    }
    if (_saving) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('正在保存')));
      return;
    }
    if (_reviewing) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('正在核对')));
      return;
    }
    _confirmDiscardAndPop();
  }

  Future<void> _confirmDiscardAndPop() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: discardChangesConfirmation,
    );
    if (!mounted || discard != true) {
      return;
    }
    setState(() {
      _allowPop = true;
      _dirty = false;
    });
    _popAfterFrameIfCurrent();
  }

  void _popAfterFrameIfCurrent() {
    popAfterFrameIfCurrent(context, () => mounted);
  }
}
