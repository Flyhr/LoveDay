import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_month_grid.dart';
import 'diary_repository.dart';
import 'diary_requests.dart';
import 'diary_signals.dart';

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

  Notebook? _notebook;
  bool _loading = true;
  bool _loadUnavailable = false;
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
  bool _allowPop = false;
  String? _saveError;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;
  _PendingWrite? _pendingWrite;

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
                      _ownershipCard(),
                      if (_conflict) ...[
                        const SizedBox(height: 12),
                        _conflictBanner(),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: 12),
                        _saveErrorBanner(_saveError!),
                      ],
                      const SizedBox(height: 16),
                      TextField(
                        controller: _titleController,
                        enabled: !_saving && !_reloading,
                        maxLines: 1,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(120),
                        ],
                        decoration: const InputDecoration(hintText: '输入标题'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _bodyController,
                        enabled: !_saving && !_reloading,
                        minLines: 12,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        textAlignVertical: TextAlignVertical.top,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(20000),
                        ],
                        decoration: const InputDecoration(
                          hintText: '输入正文',
                          alignLabelWithHint: true,
                        ),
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
                    retryAfterSeconds: _retryAfterSeconds,
                    retryAfterGeneration: _retryAfterGeneration,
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

  Widget _ownershipCard() {
    final recordDate = _recordDate;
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
            '归属：个人本 · 仅自己可见',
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
                    : '记录日期：${formatChineseDate(recordDate)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              TextButton(
                onPressed: _saving || _reloading ? null : _pickDate,
                child: const Text('选择日期'),
              ),
            ],
          ),
        ],
      ),
    );
  }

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

  Widget _saveErrorBanner(String message) {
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

  Widget _loadErrorScaffold() {
    final notFound = _loadError?.code == ApiErrorCode.notFound;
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
    setState(() {
      _loading = true;
      _loadUnavailable = false;
      _loadError = null;
      _loadRetryAfterSeconds = null;
      _saveError = null;
      _conflict = false;
      _pendingWrite = null;
    });

    try {
      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isCurrent(epoch, generation)) {
        return;
      }

      Entry? entry;
      final entryId = widget.entryId;
      if (entryId != null) {
        entry = await ref
            .read(personalDiaryRepositoryProvider)
            .getEntry(entryId);
        if (!_isCurrent(epoch, generation)) {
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
        _notebook = notebook;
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
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadUnavailable = true;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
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
    }
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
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
    final notebook = _notebook;
    final recordDate = _recordDate;
    final body = _bodyController.text;
    final title = _titleController.text;
    final version = _version;
    if (notebook == null || recordDate == null) {
      return;
    }
    if (body.trim().isEmpty) {
      setState(() {
        _saveError = '请填写正文';
      });
      return;
    }
    if (widget.entryId != null && version == null) {
      return;
    }

    final fingerprint = _fingerprint(
      title: title,
      body: body,
      recordDate: recordDate,
      version: version,
    );
    var pending = _pendingWrite;
    if (pending != null &&
        pending.fingerprint != fingerprint &&
        pending.uncertain) {
      final proceed = await _confirmUncertainRewrite();
      if (!mounted || !proceed) {
        return;
      }
      pending = null;
    }
    if (pending == null || pending.fingerprint != fingerprint) {
      pending = _PendingWrite(
        key: EntryIdempotencyKey.generate(),
        fingerprint: fingerprint,
      );
    }
    _pendingWrite = pending;

    final epoch = ref.read(diarySessionEpochProvider);
    setState(() {
      _saving = true;
      _saveError = null;
      _conflict = false;
      _retryAfterSeconds = null;
    });

    try {
      final repository = ref.read(personalDiaryRepositoryProvider);
      if (widget.entryId == null) {
        await repository.createEntry(
          request: EntryCreateRequest(
            notebookId: notebook.id,
            recordDate: recordDate,
            title: title,
            body: body,
          ),
          idempotencyKey: pending.key,
        );
      } else {
        await repository.updateEntry(
          id: widget.entryId!,
          request: EntryUpdateRequest(
            recordDate: recordDate,
            title: title,
            body: body,
            version: version!,
          ),
          idempotencyKey: pending.key,
        );
      }
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _pendingWrite = null;
      setState(() {
        _saving = false;
        _allowPop = true;
        _dirty = false;
      });
      ref.read(diaryRevisionProvider.notifier).bump();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.entryId == null ? '日记已保存' : '日记已更新')),
      );
      _popAfterFrameIfCurrent();
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _handleSaveError(error, pending);
    }
  }

  String _fingerprint({
    required String title,
    required String body,
    required IsoDate recordDate,
    required int? version,
  }) {
    return jsonEncode([
      widget.entryId ?? 'new',
      version,
      recordDate.value,
      title,
      body,
    ]);
  }

  void _handleSaveError(ApiException error, _PendingWrite pending) {
    if (error.code == ApiErrorCode.versionConflict) {
      _pendingWrite = null;
      setState(() {
        _saving = false;
        _conflict = true;
        _saveError = null;
        _retryAfterSeconds = null;
      });
      return;
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      _pendingWrite = null;
      setState(() {
        _saving = false;
        _saveError = '请求状态已变化，请重试保存';
        _retryAfterSeconds = null;
      });
      return;
    }
    if (error.code == ApiErrorCode.notFound) {
      _pendingWrite = null;
      setState(() {
        _saving = false;
        _saveError = '日记不存在或已删除';
        _retryAfterSeconds = null;
      });
      return;
    }
    if (error.isNetwork || error.statusCode == 500) {
      _pendingWrite = _PendingWrite(
        key: pending.key,
        fingerprint: pending.fingerprint,
        uncertain: true,
      );
    }
    setState(() {
      _saving = false;
      _saveError = error.isNetwork
          ? '网络不可用，保存结果未确认，请重试'
          : error.code == ApiErrorCode.internalError
          ? '服务出现异常，保存结果未确认，请重试'
          : error.message;
      _retryAfterSeconds = error.retryAfterSeconds;
      if (error.retryAfterSeconds != null) {
        _retryAfterGeneration++;
      }
    });
  }

  Future<void> _reloadLatest() async {
    final entryId = widget.entryId;
    if (entryId == null || _reloading) {
      return;
    }
    if (_dirty) {
      final confirmed = await _confirmReload();
      if (!mounted || !confirmed) {
        return;
      }
    }
    final epoch = ref.read(diarySessionEpochProvider);
    setState(() {
      _reloading = true;
      _saveError = null;
      _retryAfterSeconds = null;
    });
    try {
      final entry = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(entryId);
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _setControllerTexts(entry.title, entry.body);
      setState(() {
        _recordDate = entry.recordDate;
        _originalRecordDate = entry.recordDate;
        _originalTitle = entry.title;
        _originalBody = entry.body;
        _version = entry.version;
        _dirty = false;
        _conflict = false;
        _reloading = false;
        _saveError = null;
        _pendingWrite = null;
      });
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      setState(() {
        _reloading = false;
        _saveError = error.message;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  Future<bool> _confirmReload() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
      ),
    );
    return result ?? false;
  }

  Future<bool> _confirmUncertainRewrite() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('上次保存结果未确认'),
        content: const Text('修改内容后重新保存可能产生重复日记。可返回列表确认，或继续保存当前修改。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('继续保存'),
          ),
        ],
      ),
    );
    return result ?? false;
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
    final discard = await _confirmDiscard();
    if (!mounted || !discard) {
      return;
    }
    if (_pendingWrite?.uncertain == true) {
      ref.read(diaryRevisionProvider.notifier).bump();
    }
    setState(() {
      _allowPop = true;
      _dirty = false;
    });
    _popAfterFrameIfCurrent();
  }

  void _popAfterFrameIfCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) {
        context.pop();
      }
    });
  }

  Future<bool> _confirmDiscard() async {
    final uncertain = _pendingWrite?.uncertain == true;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        content: uncertain ? const Text('上次保存结果未确认，放弃后请先在列表确认。') : null,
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
      ),
    );
    return result ?? false;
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
      _retryAfterSeconds = null;
      _pendingWrite = null;
    });
  }
}

class _PendingWrite {
  const _PendingWrite({
    required this.key,
    required this.fingerprint,
    this.uncertain = false,
  });

  final EntryIdempotencyKey key;
  final String fingerprint;
  final bool uncertain;
}
