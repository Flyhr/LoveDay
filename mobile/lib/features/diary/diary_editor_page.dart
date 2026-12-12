import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../drafts/draft_dialogs.dart';
import '../drafts/draft_models.dart';
import '../drafts/draft_presentation.dart';
import '../drafts/draft_store.dart';
import '../drafts/draft_sync_controller.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_month_grid.dart';
import 'diary_repository.dart';
import 'diary_signals.dart';
import 'offline_diary_view.dart';

class DiaryEditorPage extends ConsumerStatefulWidget {
  const DiaryEditorPage({super.key, this.entryId, this.initialDate});

  final String? entryId;
  final IsoDate? initialDate;

  @override
  ConsumerState<DiaryEditorPage> createState() => _DiaryEditorPageState();
}

class _DiaryEditorPageState extends ConsumerState<DiaryEditorPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();

  bool _loading = true;
  bool _loadUnavailable = false;
  ApiException? _loadError;
  int _requestGeneration = 0;
  int? _loadRetryAfterSeconds;
  int _loadRetryAfterGeneration = 0;

  String? _notebookId;
  String? _draftId;
  PendingSyncItem? _draftPending;
  IsoDate? _recordDate;
  IsoDate? _originalRecordDate;
  int? _version;
  String _originalTitle = '';
  String _originalBody = '';
  bool _dirty = false;
  bool _suppressTextChanges = false;

  bool _saving = false;
  bool _reloading = false;
  bool _conflict = false;
  bool _allowPop = false;
  String? _saveError;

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
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _clearForSessionChange();
    });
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
      if (previous?.syncing != true || next.syncing || _saving || !mounted) {
        return;
      }
      _handleSyncFinished();
    });

    if (_loading) {
      return Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(title: Text(_pageTitle)),
        body: SafeArea(
          child: Center(
            child: Semantics(
              label: '正在加载日记',
              child: const CircularProgressIndicator(
                color: LoveDayColors.purple,
              ),
            ),
          ),
        ),
      );
    }

    if (_loadError != null || _loadUnavailable) {
      return _loadErrorScaffold();
    }

    return PopScope(
      canPop: !_saving && !_reloading && (!_dirty || _allowPop),
      onPopInvokedWithResult: _handlePopInvoked,
      child: Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(title: Text(_pageTitle)),
        body: SafeArea(
          child: Column(
            children: [
              if (_reloading)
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
                        onPickDate: _saving || _reloading ? null : _pickDate,
                      ),
                      if (_conflict) ...[
                        const SizedBox(height: 12),
                        _conflictBanner(),
                      ],
                      if (_draftPending != null && !_conflict) ...[
                        const SizedBox(height: 12),
                        DraftPendingStatusCard(
                          pending: _draftPending!,
                          online: ref.read(draftSyncControllerProvider).online,
                          enabled: !_saving,
                          onRetry: _retryPending,
                          onMarkWritten: _markWrittenPending,
                        ),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: 12),
                        DraftMessageBanner(message: _saveError!),
                      ],
                      const SizedBox(height: 16),
                      DraftEditorFields(
                        titleController: _titleController,
                        bodyController: _bodyController,
                        enabled: !_saving && !_reloading,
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
                    label: '保存',
                    primary: true,
                    busy: _saving,
                    onPressed: _reloading ? null : _save,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _pageTitle => widget.entryId == null ? '写日记' : '编辑日记';

  Widget _conflictBanner() {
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
            '内容已在其他地方更新',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: _reloading ? null : _reloadLatest,
                child: const Text('重新加载'),
              ),
              TextButton(
                onPressed: _reloading ? null : _keepMyChanges,
                child: const Text('保留我的修改'),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _conflict = false;
                  });
                },
                child: const Text('继续编辑'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _loadErrorScaffold() {
    final notFound = _loadError?.code == ApiErrorCode.notFound;
    final drafts = ref.watch(draftSyncControllerProvider);
    final message = notFound
        ? '日记不存在'
        : _loadUnavailable
        ? '没有可写的个人日记本'
        : _loadError?.message ?? '无法加载日记';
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
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (notFound)
                    FilledButton(
                      onPressed: () => context.pop(),
                      child: const Text('返回'),
                    )
                  else
                    RetryActionButton(
                      label: '重试',
                      primary: true,
                      retryAfterSeconds: _loadRetryAfterSeconds,
                      retryAfterGeneration: _loadRetryAfterGeneration,
                      onPressed: _load,
                    ),
                  if (drafts.canOpenDrafts) ...[
                    const SizedBox(height: 8),
                    const LocalDraftsButton(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _load() async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    final store = ref.read(draftSyncControllerProvider).store;
    setState(() {
      _loading = true;
      _loadUnavailable = false;
      _loadError = null;
      _loadRetryAfterSeconds = null;
      _saveError = null;
      _conflict = false;
      _draftPending = null;
      _saving = false;
      _reloading = false;
    });
    if (store == null) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = const ApiException(
          code: ApiErrorCode.invalidResponse,
          message: '本地草稿不可用',
        );
      });
      return;
    }

    try {
      Draft? draft;
      final entryId = widget.entryId;
      if (entryId != null) {
        draft = await store.findDraftForEntry(entryId);
        if (!_isCurrent(epoch, generation, store)) {
          return;
        }
      }
      if (draft != null) {
        final loadedDraft = draft;
        final personalNotebookId = await store.readLastPersonalNotebookId();
        if (!_isCurrent(epoch, generation, store)) {
          return;
        }
        if (personalNotebookId != null &&
            personalNotebookId != loadedDraft.notebookId) {
          setState(() {
            _loading = false;
            _loadError = const ApiException(
              code: ApiErrorCode.notFound,
              message: '日记不存在',
            );
          });
          return;
        }
        final recordDate = IsoDate.parse(loadedDraft.recordDate);
        final pending = await store.findLatestPendingItemForDraft(
          loadedDraft.id,
        );
        if (!_isCurrent(epoch, generation, store)) {
          return;
        }
        _setControllerTexts(loadedDraft.title, loadedDraft.body);
        setState(() {
          _notebookId = loadedDraft.notebookId;
          _draftId = loadedDraft.id;
          _draftPending = pending;
          _version = loadedDraft.baseVersion;
          _recordDate = recordDate;
          _originalRecordDate = recordDate;
          _originalTitle = loadedDraft.title;
          _originalBody = loadedDraft.body;
          _dirty = false;
          _allowPop = false;
          _loading = false;
          _loadError = null;
          _conflict = pending?.status == DraftSyncStatus.conflict;
          _saveError = pending?.status == DraftSyncStatus.needsReview
              ? '保存结果需要人工核对'
              : null;
        });
        return;
      }

      final session = ref.read(draftSyncControllerProvider);
      if (!session.online) {
        final loaded = await _loadLocalEntry(entryId, store, epoch, generation);
        if (loaded) {
          return;
        }
        if (!_isCurrent(epoch, generation, store)) {
          return;
        }
        setState(() {
          _loading = false;
          _loadError = const ApiException(
            code: ApiErrorCode.network,
            message: '网络不可用，请检查连接后重试',
            isNetwork: true,
          );
        });
        return;
      }

      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      await ref
          .read(draftSyncControllerProvider.notifier)
          .rememberPersonalNotebook(notebook.id);
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }

      Entry? entry;
      if (entryId != null) {
        entry = await ref
            .read(personalDiaryRepositoryProvider)
            .getEntry(entryId);
        if (!_isCurrent(epoch, generation, store)) {
          return;
        }
        if (entry.notebookId != notebook.id) {
          setState(() {
            _loading = false;
            _loadError = const ApiException(
              code: ApiErrorCode.notFound,
              message: '日记不存在',
            );
          });
          return;
        }
      }

      final recordDate =
          entry?.recordDate ?? widget.initialDate ?? todayIsoDate();
      _setControllerTexts(entry?.title ?? '', entry?.body ?? '');
      setState(() {
        _notebookId = notebook.id;
        _draftId = null;
        _draftPending = null;
        _version = entry?.version;
        _recordDate = recordDate;
        _originalRecordDate = recordDate;
        _originalTitle = entry?.title ?? '';
        _originalBody = entry?.body ?? '';
        _dirty = false;
        _allowPop = false;
        _loading = false;
        _loadError = null;
      });
    } on PersonalNotebookUnavailable {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadUnavailable = true;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      if (error.isNetwork) {
        final loaded = await _loadLocalEntry(
          widget.entryId,
          store,
          epoch,
          generation,
        );
        if (loaded) {
          return;
        }
      }
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = error;
        _loadRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _loadRetryAfterGeneration++;
        }
      });
    } on DraftStoreException catch (error) {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = ApiException(
          code: ApiErrorCode.invalidResponse,
          message: draftStoreErrorMessage(error),
        );
      });
    } on FormatException {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = const ApiException(
          code: ApiErrorCode.invalidResponse,
          message: '草稿数据异常',
        );
      });
    }
  }

  bool _isCurrent(int epoch, int generation, [DraftStore? store]) {
    return isDraftRequestCurrent(
      ref,
      mounted: mounted,
      generation: generation,
      expectedGeneration: _requestGeneration,
      epoch: epoch,
      store: store,
    );
  }

  /// 离线打开已有日记（缓存快照）或新建（上次已确认的个人本）。
  Future<bool> _loadLocalEntry(
    String? entryId,
    DraftStore store,
    int epoch,
    int generation,
  ) async {
    if (entryId != null) {
      final local = await loadLocalEntryDetail(store, entryId);
      if (local == null) {
        return false;
      }
      if (!_isCurrent(epoch, generation, store)) {
        return true;
      }
      _setControllerTexts(local.entry.title, local.entry.body);
      setState(() {
        _notebookId = local.entry.notebookId;
        _draftId = null;
        _draftPending = null;
        _version = local.entry.version;
        _recordDate = local.entry.recordDate;
        _originalRecordDate = local.entry.recordDate;
        _originalTitle = local.entry.title;
        _originalBody = local.entry.body;
        _dirty = false;
        _allowPop = false;
        _loading = false;
        _loadError = null;
      });
      return true;
    }

    final notebookId = await store.readLastPersonalNotebookId();
    if (notebookId == null) {
      return false;
    }
    if (!_isCurrent(epoch, generation, store)) {
      return true;
    }
    final recordDate = widget.initialDate ?? todayIsoDate();
    _setControllerTexts('', '');
    setState(() {
      _notebookId = notebookId;
      _draftId = null;
      _draftPending = null;
      _version = null;
      _recordDate = recordDate;
      _originalRecordDate = recordDate;
      _originalTitle = '';
      _originalBody = '';
      _dirty = false;
      _allowPop = false;
      _loading = false;
      _loadError = null;
    });
    return true;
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
    if (_saving || _reloading) {
      return;
    }
    final store = ref.read(draftSyncControllerProvider).store;
    final notebookId = _notebookId;
    final recordDate = _recordDate;
    final entryId = widget.entryId;
    final body = _bodyController.text;
    final title = _titleController.text;
    if (store == null || notebookId == null || recordDate == null) {
      return;
    }
    if (body.trim().isEmpty) {
      setState(() {
        _saveError = '请填写正文';
      });
      return;
    }

    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    setState(() {
      _saving = true;
      _saveError = null;
      _conflict = false;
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
          isCurrent: () => _isCurrent(epoch, generation, store),
          onSaved: (result) {
            setState(() {
              _draftId = result.draft.id;
              _version = result.draft.baseVersion;
              _originalRecordDate = recordDate;
              _originalTitle = title;
              _originalBody = body;
              _dirty = false;
              _allowPop = true;
              _draftPending = result.pendingItem;
              _saveError = null;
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
          _draftPending = null;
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
          _draftPending = pending;
          _version = draft.baseVersion;
          _conflict = pending?.status == DraftSyncStatus.conflict;
          _saveError = switch (pending?.status) {
            DraftSyncStatus.needsReview => '保存结果需要人工核对',
            DraftSyncStatus.uncertain => '保存结果未确认，请核对后重试',
            DraftSyncStatus.blocked => '无法同步，请核对后重试',
            _ => null,
          };
        });
      case DraftSaveOffline():
        if (!mounted) {
          return;
        }
        setState(() {
          _saving = false;
        });
      case DraftSaveMessage(:final message):
        _setSaveError(message);
    }
  }

  void _setSaveError(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _saveError = message;
    });
  }

  Future<void> _reloadLatest() async {
    final entryId = widget.entryId;
    if (entryId == null || _reloading) {
      return;
    }
    if (_dirty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: reloadLatestConfirmation,
      );
      if (!mounted || confirmed != true) {
        return;
      }
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    final store = ref.read(draftSyncControllerProvider).store;
    setState(() {
      _reloading = true;
      _saveError = null;
    });
    try {
      final entry = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      final draftId = _draftId;
      if (store != null && draftId != null) {
        try {
          await store.deleteDraft(draftId);
        } on DraftNotFoundException {
          // The draft is already gone.
        }
      }
      _setControllerTexts(entry.title, entry.body);
      setState(() {
        _draftId = null;
        _draftPending = null;
        _recordDate = entry.recordDate;
        _originalRecordDate = entry.recordDate;
        _originalTitle = entry.title;
        _originalBody = entry.body;
        _version = entry.version;
        _dirty = false;
        _conflict = false;
        _reloading = false;
        _saveError = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _reloading = false;
        _saveError = error.message;
      });
    } on DraftStoreException catch (error) {
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _reloading = false;
        _saveError = draftStoreErrorMessage(error);
      });
    }
  }

  Future<void> _keepMyChanges() async {
    final entryId = widget.entryId;
    final store = ref.read(draftSyncControllerProvider).store;
    final draftId = _draftId;
    final notebookId = _notebookId;
    final recordDate = _recordDate;
    if (entryId == null ||
        store == null ||
        draftId == null ||
        notebookId == null ||
        recordDate == null) {
      return;
    }
    final session = ref.read(draftSyncControllerProvider);
    if (!session.online) {
      _setSaveError('联网并登录后可核对');
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    setState(() {
      _reloading = true;
      _saveError = null;
    });
    try {
      final latest = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      if (latest.notebookId != notebookId) {
        setState(() {
          _reloading = false;
          _saveError = '日记已不可访问';
        });
        return;
      }
      final result = await store.saveDraft(
        draftId: draftId,
        notebookId: notebookId,
        recordDate: recordDate,
        title: _titleController.text,
        body: _bodyController.text,
        entryId: entryId,
        baseVersion: latest.version,
      );
      if (!_isCurrent(epoch, generation, store)) {
        return;
      }
      setState(() {
        _draftId = result.draft.id;
        _version = latest.version;
        _draftPending = result.pendingItem;
        _conflict = false;
        _reloading = false;
        _saveError = null;
        _originalRecordDate = recordDate;
        _originalTitle = _titleController.text;
        _originalBody = _bodyController.text;
        _dirty = false;
        _allowPop = true;
      });
      await ref
          .read(draftSyncControllerProvider.notifier)
          .syncNow(manual: true);
      if (!mounted) {
        return;
      }
      final (remaining, pending) = await store.readDraftWithLatestPending(
        result.draft.id,
      );
      if (!mounted) {
        return;
      }
      if (remaining == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日记已更新')));
        _popAfterFrameIfCurrent();
        return;
      }
      setState(() {
        _draftPending = pending;
        _version = remaining.baseVersion;
        _conflict = pending?.status == DraftSyncStatus.conflict;
      });
    } on DraftStoreException catch (error) {
      _setSaveError(draftStoreErrorMessage(error));
    } on ApiException catch (error) {
      _setSaveError(error.message);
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
        _saveError = draftStoreErrorMessage(error);
      });
      return;
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() {
        _saveError = '草稿状态刷新失败，请稍后重试';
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
          _draftPending = null;
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('草稿已同步，当前修改未保存')));
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.entryId == null ? '日记已保存' : '日记已更新')),
      );
      setState(() {
        _draftPending = null;
        _allowPop = true;
      });
      _popAfterFrameIfCurrent();
      return;
    }
    setState(() {
      _draftPending = pending;
      _version = draft!.baseVersion;
      _conflict = pending?.status == DraftSyncStatus.conflict;
    });
  }

  Future<void> _retryPending(PendingSyncItem pending) async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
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
      if (draft == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('日记已保存')));
        _popAfterFrameIfCurrent();
        return;
      }
      setState(() {
        _draftPending = latestPending;
        _version = draft.baseVersion;
        _conflict = latestPending?.status == DraftSyncStatus.conflict;
      });
    } on Object {
      _setSaveError('无法重试，请稍后');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _markWrittenPending(PendingSyncItem pending) async {
    final draftId = _draftId;
    if (draftId == null || _saving) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: markWrittenConfirmation,
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await ref
          .read(draftSyncControllerProvider.notifier)
          .markWritten(
            draftId: draftId,
            pendingItemId: pending.id,
            draftRevision: pending.draftRevision,
          );
      final store = ref.read(draftSyncControllerProvider).store;
      Draft? draft;
      PendingSyncItem? latestPending;
      if (store != null) {
        (draft, latestPending) = await store.readDraftWithLatestPending(
          draftId,
        );
        if (!mounted ||
            !identical(ref.read(draftSyncControllerProvider).store, store)) {
          return;
        }
      }
      if (!mounted) {
        return;
      }
      if (draft == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已标记')));
        _popAfterFrameIfCurrent();
      } else {
        final version = draft.baseVersion;
        setState(() {
          _draftPending = latestPending;
          _version = version;
          _conflict = latestPending?.status == DraftSyncStatus.conflict;
        });
      }
    } on Object {
      _setSaveError('无法标记，请稍后');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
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
    if (_reloading) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('正在重新加载')));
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

  void _clearForSessionChange() {
    _requestGeneration++;
    _suppressTextChanges = true;
    _titleController.clear();
    _bodyController.clear();
    _suppressTextChanges = false;
    setState(() {
      _notebookId = null;
      _draftId = null;
      _draftPending = null;
      _loading = true;
      _loadUnavailable = false;
      _loadError = null;
      _loadRetryAfterSeconds = null;
      _recordDate = null;
      _originalRecordDate = null;
      _version = null;
      _originalTitle = '';
      _originalBody = '';
      _dirty = false;
      _saving = false;
      _reloading = false;
      _conflict = false;
      _allowPop = false;
      _saveError = null;
    });
  }
}
