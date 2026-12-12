import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import '../diary/diary_month_grid.dart';
import '../diary/diary_repository.dart';
import '../diary/diary_requests.dart';
import '../diary/diary_signals.dart';
import '../drafts/draft_dialogs.dart';
import '../drafts/draft_presentation.dart';
import '../notebooks/notebook_repository.dart';

class CoupleEntryEditorPage extends ConsumerStatefulWidget {
  const CoupleEntryEditorPage({
    super.key,
    required this.notebookId,
    this.entryId,
    this.initialDate,
  });

  final String notebookId;
  final String? entryId;
  final IsoDate? initialDate;

  @override
  ConsumerState<CoupleEntryEditorPage> createState() =>
      _CoupleEntryEditorPageState();
}

class _CoupleEntryEditorPageState extends ConsumerState<CoupleEntryEditorPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();

  Notebook? _notebook;
  bool _loading = true;
  ApiException? _loadError;
  int _requestGeneration = 0;
  int? _loadRetryAfterSeconds;
  int _loadRetryAfterGeneration = 0;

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
  bool _writeBlocked = false;
  bool _uncertain = false;
  bool _allowPop = false;
  String? _saveError;
  int? _saveRetryAfterSeconds;
  int _saveRetryAfterGeneration = 0;
  EntryIdempotencyKey? _pendingKey;
  String? _pendingSignature;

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

    if (_loadError != null) {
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
                        ownershipLabel: '归属：情侣本 · 双方可阅读',
                        onPickDate: _saving || _reloading ? null : _pickDate,
                      ),
                      if (_conflict) ...[
                        const SizedBox(height: 12),
                        _conflictBanner(),
                      ],
                      if (_saveError != null && !_conflict) ...[
                        const SizedBox(height: 12),
                        DraftMessageBanner(message: _saveError!),
                        if (!_writeBlocked &&
                            (_uncertain || _saveRetryAfterSeconds != null))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: RetryActionButton(
                              label: _uncertain ? '重试保存' : '重试',
                              retryAfterSeconds: _saveRetryAfterSeconds,
                              retryAfterGeneration: _saveRetryAfterGeneration,
                              onPressed: _save,
                            ),
                          ),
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
                    label: _uncertain ? '重试保存' : '保存',
                    primary: true,
                    busy: _saving,
                    retryAfterSeconds: _saveRetryAfterSeconds,
                    retryAfterGeneration: _saveRetryAfterGeneration,
                    onPressed: _writeBlocked || _reloading ? null : _save,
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
                      _loadError?.message ?? '无法加载日记',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (notFound)
                    FilledButton(onPressed: _goBack, child: const Text('返回'))
                  else
                    RetryActionButton(
                      label: '重试',
                      primary: true,
                      retryAfterSeconds: _loadRetryAfterSeconds,
                      retryAfterGeneration: _loadRetryAfterGeneration,
                      onPressed: _load,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _load({bool notify = true}) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
      _loadRetryAfterSeconds = null;
      _saveError = null;
      _saveRetryAfterSeconds = null;
      _conflict = false;
      _writeBlocked = false;
      _uncertain = false;
      _saving = false;
      _reloading = false;
      _pendingKey = null;
      _pendingSignature = null;
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = _networkError();
      });
      return;
    }

    try {
      final notebook = await ref
          .read(notebookRepositoryProvider)
          .findById(widget.notebookId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (notebook == null || notebook.kind != NotebookKind.couple) {
        setState(() {
          _loading = false;
          _notebook = null;
          _loadError = const ApiException(
            code: ApiErrorCode.notFound,
            message: '情侣本不存在或已不可访问',
          );
        });
        return;
      }
      if (notebook.status == NotebookStatus.archived) {
        setState(() {
          _loading = false;
          _notebook = notebook;
          _loadError = const ApiException(
            code: ApiErrorCode.notFound,
            message: '情侣本已归档，无法写入',
          );
        });
        return;
      }

      final entryId = widget.entryId;
      if (entryId != null) {
        final entry = await ref
            .read(personalDiaryRepositoryProvider)
            .getEntry(entryId);
        if (!_isCurrent(epoch, generation)) {
          return;
        }
        if (entry.notebookId != notebook.id || !entry.isAuthor) {
          setState(() {
            _loading = false;
            _notebook = notebook;
            _loadError = const ApiException(
              code: ApiErrorCode.notFound,
              message: '日记不存在或不可编辑',
            );
          });
          return;
        }
        _setControllerTexts(entry.title, entry.body);
        setState(() {
          _notebook = notebook;
          _version = entry.version;
          _recordDate = entry.recordDate;
          _originalRecordDate = entry.recordDate;
          _originalTitle = entry.title;
          _originalBody = entry.body;
          _dirty = false;
          _allowPop = false;
          _loading = false;
          _loadError = null;
        });
        return;
      }

      final recordDate = widget.initialDate ?? todayIsoDate();
      _setControllerTexts('', '');
      setState(() {
        _notebook = notebook;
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
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      setState(() {
        _loading = false;
        _notebook = null;
        _loadError = error;
        _loadRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _loadRetryAfterGeneration++;
        }
      });
    }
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
    if (_saving || _reloading || _writeBlocked) {
      return;
    }
    final notebook = _notebook;
    final recordDate = _recordDate;
    final entryId = widget.entryId;
    final version = _version;
    final title = _titleController.text;
    final body = _bodyController.text;
    if (notebook == null || recordDate == null) {
      return;
    }
    if (entryId != null && version == null) {
      return;
    }
    if (body.trim().isEmpty) {
      setState(() {
        _saveError = '请填写正文';
        _uncertain = false;
        _saveRetryAfterSeconds = null;
      });
      return;
    }
    if (!requireOnlineAction(context, ref)) {
      return;
    }

    final signature = [
      entryId ?? '',
      recordDate.value,
      title,
      body,
      version?.toString() ?? '',
    ].join('\u0000');
    if (_uncertain && signature != _pendingSignature) {
      setState(() {
        _saveError = '保存结果未确认，请先重试保存或返回列表核对';
      });
      return;
    }
    if (_pendingKey == null ||
        (!_uncertain && _pendingSignature != signature)) {
      _pendingKey = EntryIdempotencyKey.generate();
      _pendingSignature = signature;
    }
    final key = _pendingKey!;
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    setState(() {
      _saving = true;
      _saveError = null;
      _saveRetryAfterSeconds = null;
      _conflict = false;
    });

    try {
      final entry = entryId == null
          ? await ref
                .read(personalDiaryRepositoryProvider)
                .createEntry(
                  request: EntryCreateRequest(
                    notebookId: notebook.id,
                    recordDate: recordDate,
                    title: title,
                    body: body,
                  ),
                  idempotencyKey: key,
                )
          : await ref
                .read(personalDiaryRepositoryProvider)
                .updateEntry(
                  id: entryId,
                  request: EntryUpdateRequest(
                    recordDate: recordDate,
                    title: title,
                    body: body,
                    version: version!,
                  ),
                  idempotencyKey: key,
                );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _version = entry.version;
        _recordDate = entry.recordDate;
        _originalRecordDate = entry.recordDate;
        _originalTitle = entry.title;
        _originalBody = entry.body;
        _dirty = false;
        _allowPop = true;
        _saving = false;
        _conflict = false;
        _writeBlocked = false;
        _uncertain = false;
        _saveError = null;
      });
      ref.read(diaryRevisionProvider.notifier).bump();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(entryId == null ? '日记已保存' : '日记已更新')),
      );
      _popAfterFrameIfCurrent();
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      _handleSaveError(error);
    }
  }

  void _handleSaveError(ApiException error) {
    if (error.code == ApiErrorCode.notFound) {
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _saving = false;
        _uncertain = false;
        _writeBlocked = true;
        _saveError = '无法继续写入该日记本，正文已保留在当前页面';
      });
      return;
    }
    if (error.code == ApiErrorCode.versionConflict) {
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _saving = false;
        _uncertain = false;
        _conflict = true;
        _saveError = '内容已更新，请重新加载后再试';
      });
      return;
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _saving = false;
        _uncertain = false;
        _writeBlocked = true;
        _saveError = '请求状态已变化，请返回列表确认后再试';
      });
      return;
    }
    if (error.code == ApiErrorCode.purgeExpired) {
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _saving = false;
        _uncertain = false;
        _writeBlocked = true;
        _saveError = '日记已超过可恢复期限';
      });
      return;
    }

    final definitelyNotSent = error.isDefinitelyNotSent;
    if (definitelyNotSent) {
      _pendingKey = null;
      _pendingSignature = null;
    }
    final unknown =
        !definitelyNotSent &&
        (error.isNetwork || error.statusCode == 500 || error.statusCode == 503);
    if (unknown) {
      ref.read(diaryRevisionProvider.notifier).bump();
    }
    if (error.isNetwork) {
      showActionToast(context, networkUnavailableMessage);
    }
    setState(() {
      _saving = false;
      _uncertain = unknown;
      _saveError = unknown
          ? '保存结果未确认，请重试'
          : error.isNetwork
          ? '网络不可用，请联网后重试'
          : error.message;
      _saveRetryAfterSeconds = error.retryAfterSeconds;
      if (error.retryAfterSeconds != null) {
        _saveRetryAfterGeneration++;
      }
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
    setState(() {
      _reloading = true;
      _saveError = null;
      _saveRetryAfterSeconds = null;
    });
    if (!requireOnlineAction(context, ref)) {
      setState(() {
        _reloading = false;
      });
      return;
    }
    try {
      final notebook = await ref
          .read(notebookRepositoryProvider)
          .findById(widget.notebookId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (notebook == null ||
          notebook.kind != NotebookKind.couple ||
          notebook.status == NotebookStatus.archived) {
        setState(() {
          _reloading = false;
          _writeBlocked = true;
          _saveError = '情侣本已不可写入';
        });
        return;
      }
      final entry = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (entry.notebookId != notebook.id || !entry.isAuthor) {
        setState(() {
          _reloading = false;
          _writeBlocked = true;
          _saveError = '日记不存在或不可编辑';
        });
        return;
      }
      _setControllerTexts(entry.title, entry.body);
      setState(() {
        _pendingKey = null;
        _pendingSignature = null;
        _recordDate = entry.recordDate;
        _originalRecordDate = entry.recordDate;
        _originalTitle = entry.title;
        _originalBody = entry.body;
        _version = entry.version;
        _dirty = false;
        _conflict = false;
        _reloading = false;
        _writeBlocked = false;
        _uncertain = false;
        _saveError = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation) || !mounted) {
        return;
      }
      if (error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      setState(() {
        _reloading = false;
        _writeBlocked = error.code == ApiErrorCode.notFound;
        _saveError = error.code == ApiErrorCode.notFound
            ? '日记不存在或不可编辑'
            : error.message;
      });
    }
  }

  Future<void> _keepMyChanges() async {
    final entryId = widget.entryId;
    if (entryId == null || _reloading) {
      return;
    }
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    setState(() {
      _reloading = true;
      _saveError = null;
      _saveRetryAfterSeconds = null;
    });
    try {
      final notebook = await ref
          .read(notebookRepositoryProvider)
          .findById(widget.notebookId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (notebook == null ||
          notebook.kind != NotebookKind.couple ||
          notebook.status == NotebookStatus.archived) {
        setState(() {
          _reloading = false;
          _writeBlocked = true;
          _saveError = '情侣本已不可写入';
        });
        return;
      }
      final latest = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (latest.notebookId != notebook.id || !latest.isAuthor) {
        setState(() {
          _reloading = false;
          _writeBlocked = true;
          _saveError = '日记不存在或不可编辑';
        });
        return;
      }
      _pendingKey = null;
      _pendingSignature = null;
      setState(() {
        _version = latest.version;
        _conflict = false;
        _reloading = false;
        _writeBlocked = false;
        _uncertain = false;
        _saveError = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation) || !mounted) {
        return;
      }
      if (error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      setState(() {
        _reloading = false;
        _writeBlocked = error.code == ApiErrorCode.notFound;
        _saveError = error.code == ApiErrorCode.notFound
            ? '日记不存在或不可编辑'
            : error.message;
      });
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
      _notebook = null;
      _loading = true;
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
      _writeBlocked = false;
      _uncertain = false;
      _allowPop = false;
      _saveError = null;
      _saveRetryAfterSeconds = null;
      _pendingKey = null;
      _pendingSignature = null;
    });
    _load(notify: false);
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: networkUnavailableMessage,
      isNetwork: true,
    );
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/couple/${widget.notebookId}');
    }
  }
}
