import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../couple/accept_invite_dialog.dart';
import '../couple/couple_models.dart';
import '../couple/couple_repository.dart';
import '../couple/couple_requests.dart';
import '../diary/diary_models.dart';
import '../diary/diary_signals.dart';
import 'notebook_repository.dart';

class NotebooksPage extends ConsumerStatefulWidget {
  const NotebooksPage({super.key});

  @override
  ConsumerState<NotebooksPage> createState() => _NotebooksPageState();
}

class _NotebooksPageState extends ConsumerState<NotebooksPage> {
  final ScrollController _scrollController = ScrollController();

  List<Notebook> _notebooks = const [];
  String? _nextCursor;
  bool _loading = true;
  bool _refreshing = false;
  bool _loadingMore = false;
  ApiException? _error;
  ApiException? _moreError;
  int _requestGeneration = 0;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;
  DateTime? _retryBlockedUntil;
  int? _moreRetryAfterSeconds;
  int _moreRetryAfterGeneration = 0;
  DateTime? _moreRetryBlockedUntil;

  CoupleInvitation? _invitation;
  CoupleIdempotencyKey? _inviteKey;
  bool _creatingInvite = false;
  String? _inviteError;
  int? _inviteRetryAfterSeconds;
  int _inviteRetryAfterGeneration = 0;

  String? _archivingNotebookId;
  CoupleIdempotencyKey? _archiveKey;
  String? _archiveKeyNotebookId;
  int? _archiveKeyVersion;
  String? _archiveError;
  int? _archiveRetryAfterSeconds;
  int _archiveRetryAfterGeneration = 0;
  DateTime? _archiveRetryBlockedUntil;
  Notebook? _archiveRetryNotebook;

  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadFirst(showInitial: true);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _requestGeneration++;
      _invitation = null;
      _inviteKey = null;
      _inviteError = null;
      _inviteRetryAfterSeconds = null;
      _archiveKey = null;
      _archiveKeyNotebookId = null;
      _archiveKeyVersion = null;
      _archiveError = null;
      _archiveRetryAfterSeconds = null;
      _archiveRetryBlockedUntil = null;
      _archiveRetryNotebook = null;
      _archivingNotebookId = null;
      _navigating = false;
      setState(() {
        _notebooks = const [];
        _nextCursor = null;
        _loading = true;
        _refreshing = false;
        _loadingMore = false;
        _error = null;
        _moreError = null;
        _retryAfterSeconds = null;
        _retryBlockedUntil = null;
        _moreRetryAfterSeconds = null;
        _moreRetryBlockedUntil = null;
        _creatingInvite = false;
      });
      _loadFirst(showInitial: true, notify: false);
    });

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('日记本')),
      body: SafeArea(
        child: RefreshIndicator(
          color: LoveDayColors.purple,
          onRefresh: () => _loadFirst(showInitial: false),
          child: ListView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (_refreshing)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: LoveDayColors.purple,
                ),
              _inviteSection(),
              if (_archiveError != null) ...[
                const SizedBox(height: 12),
                _archiveErrorBanner(),
              ],
              if (_loading && _notebooks.isEmpty)
                _initialLoading()
              else if (_error != null && _notebooks.isEmpty)
                _initialError()
              else ...[
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _listErrorBanner(),
                ],
                ..._notebookSections(),
              ],
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inviteSection() {
    final invitation = _invitation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            '情侣',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        RetryActionButton(
          label: '生成邀请码',
          primary: true,
          busy: _creatingInvite,
          retryAfterSeconds: _inviteRetryAfterSeconds,
          retryAfterGeneration: _inviteRetryAfterGeneration,
          onPressed: _createInvitation,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: LoveDayColors.purpleStrong,
            side: BorderSide(
              color: LoveDayColors.outline.withValues(alpha: 0.6),
            ),
          ),
          onPressed: _openAcceptDialog,
          icon: const Icon(Icons.link_outlined),
          label: const Text('接受邀请'),
        ),
        if (_inviteError != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _inviteError!,
              style: const TextStyle(color: LoveDayColors.error),
            ),
          ),
        ],
        if (invitation != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            decoration: BoxDecoration(
              color: LoveDayColors.fieldFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  invitation.inviteCode,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(letterSpacing: 1.1),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _copyInvitation,
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('复制'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _notebookSections() {
    final personal = _notebooks
        .where((notebook) => notebook.kind == NotebookKind.personal)
        .toList();
    final activeCouples = _notebooks
        .where(
          (notebook) =>
              notebook.kind == NotebookKind.couple &&
              notebook.status == NotebookStatus.active,
        )
        .toList();
    final archivedCouples = _notebooks
        .where(
          (notebook) =>
              notebook.kind == NotebookKind.couple &&
              notebook.status == NotebookStatus.archived,
        )
        .toList();

    if (personal.isEmpty && activeCouples.isEmpty && archivedCouples.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            '还没有日记本',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ];
    }

    return [
      if (personal.isNotEmpty) ...[
        _sectionHeader('个人本'),
        for (final notebook in personal)
          _NotebookCard(
            key: ValueKey('${notebook.id}:${notebook.version}'),
            notebook: notebook,
            onOpen: () => _openNotebook(notebook),
          ),
      ],
      if (activeCouples.isNotEmpty || archivedCouples.isEmpty)
        _sectionHeader('情侣本'),
      if (activeCouples.isEmpty && archivedCouples.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('还没有情侣本', style: Theme.of(context).textTheme.bodyLarge),
        ),
      for (final notebook in activeCouples)
        _NotebookCard(
          key: ValueKey('${notebook.id}:${notebook.version}'),
          notebook: notebook,
          busy: _archivingNotebookId == notebook.id,
          onOpen: () => _openNotebook(notebook),
          onArchive: () => _confirmArchive(notebook),
        ),
      if (archivedCouples.isNotEmpty) ...[
        _sectionHeader('已归档'),
        for (final notebook in archivedCouples)
          _NotebookCard(
            key: ValueKey('${notebook.id}:${notebook.version}'),
            notebook: notebook,
            onOpen: () => _openNotebook(notebook),
          ),
      ],
    ];
  }

  Widget _sectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: LoveDayColors.mutedInk),
        ),
      ),
    );
  }

  Widget _initialLoading() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Semantics(
          label: '正在加载日记本',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      ),
    );
  }

  Widget _initialError() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              _error?.message ?? '无法加载日记本',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          const SizedBox(height: 20),
          RetryActionButton(
            label: '重试',
            primary: true,
            retryAfterSeconds: _retryAfterSeconds,
            retryAfterGeneration: _retryAfterGeneration,
            onPressed: () => _loadFirst(showInitial: true),
          ),
        ],
      ),
    );
  }

  Widget _listErrorBanner() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: LoveDayColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              _error!.message,
              style: const TextStyle(color: LoveDayColors.error),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: RetryActionButton(
              label: '重试',
              retryAfterSeconds: _retryAfterSeconds,
              retryAfterGeneration: _retryAfterGeneration,
              onPressed: () => _loadFirst(showInitial: false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _archiveErrorBanner() {
    final retryNotebook = _archiveRetryNotebook;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: LoveDayColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              _archiveError!,
              style: const TextStyle(color: LoveDayColors.error),
            ),
          ),
          if (retryNotebook != null)
            Align(
              alignment: Alignment.centerLeft,
              child: RetryActionButton(
                label: '重试解绑',
                retryAfterSeconds: _archiveRetryAfterSeconds,
                retryAfterGeneration: _archiveRetryAfterGeneration,
                onPressed: () => _performArchive(retryNotebook),
              ),
            ),
        ],
      ),
    );
  }

  Widget _footer() {
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Semantics(
            label: '正在加载更多日记本',
            child: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: LoveDayColors.purple,
              ),
            ),
          ),
        ),
      );
    }
    if (_moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                _moreError!.message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: LoveDayColors.error),
              ),
            ),
            RetryActionButton(
              label: '重试',
              retryAfterSeconds: _moreRetryAfterSeconds,
              retryAfterGeneration: _moreRetryAfterGeneration,
              onPressed: _retryLoadMore,
            ),
          ],
        ),
      );
    }
    if (_nextCursor != null && _error == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton(
            onPressed: () => _loadMore(notify: true),
            child: const Text('加载更多'),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  Future<void> _loadFirst({
    required bool showInitial,
    bool notify = true,
    bool ignoreRetryBlock = false,
  }) async {
    if (!ignoreRetryBlock &&
        (_isRetryBlocked(_retryBlockedUntil) ||
            _isRetryBlocked(_moreRetryBlockedUntil))) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _error = null;
      _moreError = null;
      _loadingMore = false;
      _retryAfterSeconds = null;
      _retryBlockedUntil = null;
      _moreRetryAfterSeconds = null;
      _moreRetryBlockedUntil = null;
      if (showInitial || _notebooks.isEmpty) {
        _loading = true;
        _nextCursor = null;
      } else {
        _refreshing = true;
      }
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = _networkError();
      });
      return;
    }

    try {
      final page = await ref
          .read(notebookRepositoryProvider)
          .listPage(limit: 20);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebooks = page.items;
        _nextCursor = page.nextCursor;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      final retryAfterSeconds = error.retryAfterSeconds;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = error;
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

  Future<void> _loadMore({bool notify = false}) async {
    final cursor = _nextCursor;
    if (cursor == null ||
        _loading ||
        _refreshing ||
        _loadingMore ||
        _error != null ||
        _moreError != null ||
        _isRetryBlocked(_retryBlockedUntil) ||
        _isRetryBlocked(_moreRetryBlockedUntil)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    if (!requireOnlineAction(context, ref, notify: notify)) {
      return;
    }
    setState(() {
      _loadingMore = true;
      _moreError = null;
      _moreRetryAfterSeconds = null;
      _moreRetryBlockedUntil = null;
    });

    try {
      final page = await ref
          .read(notebookRepositoryProvider)
          .listPage(cursor: cursor, limit: 20);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      final existingIds = _notebooks.map((notebook) => notebook.id).toSet();
      final newItems = page.items
          .where((notebook) => !existingIds.contains(notebook.id))
          .toList();
      setState(() {
        _notebooks = [..._notebooks, ...newItems];
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (error.code == ApiErrorCode.invalidCursor) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('列表已变化，已重新加载')));
        }
        await _loadFirst(showInitial: false, ignoreRetryBlock: true);
        return;
      }
      final retryAfterSeconds = error.retryAfterSeconds;
      setState(() {
        _loadingMore = false;
        _moreError = error;
        _moreRetryAfterSeconds = retryAfterSeconds;
        _moreRetryBlockedUntil = retryAfterSeconds == null
            ? null
            : DateTime.now().add(Duration(seconds: retryAfterSeconds));
        if (retryAfterSeconds != null) {
          _moreRetryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _createInvitation() async {
    if (_creatingInvite || !requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final key = _inviteKey ??= CoupleIdempotencyKey.generate();
    setState(() {
      _creatingInvite = true;
      _inviteError = null;
      _inviteRetryAfterSeconds = null;
    });

    try {
      final invitation = await ref
          .read(coupleRepositoryProvider)
          .createInvitation(idempotencyKey: key);
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      setState(() {
        _invitation = invitation;
        _creatingInvite = false;
        _inviteKey = null;
        _inviteError = null;
        _inviteRetryAfterSeconds = null;
      });
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      if (!_keepIdempotencyKey(error)) {
        _inviteKey = null;
      }
      setState(() {
        _creatingInvite = false;
        _inviteError = _inviteErrorMessage(error);
        _inviteRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _inviteRetryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _copyInvitation() async {
    final invitation = _invitation;
    if (invitation == null) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: invitation.inviteCode));
    if (!mounted) {
      return;
    }
    showActionToast(context, '邀请码已复制');
  }

  Future<void> _openAcceptDialog() async {
    if (_creatingInvite || !requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final notebook = await showDialog<Notebook>(
      context: context,
      builder: (context) => const AcceptInviteDialog(),
    );
    if (!mounted ||
        notebook == null ||
        epoch != ref.read(diarySessionEpochProvider)) {
      return;
    }
    showActionToast(context, '已接受邀请');
    await _loadFirst(showInitial: false, notify: false, ignoreRetryBlock: true);
    if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
      return;
    }
    await _openNotebook(notebook);
  }

  Future<void> _openNotebook(Notebook notebook) async {
    if (_navigating) {
      return;
    }
    _navigating = true;
    try {
      if (notebook.kind == NotebookKind.personal) {
        await context.push('/diary');
      } else {
        await context.push('/couple/${notebook.id}');
      }
    } finally {
      _navigating = false;
    }
  }

  Future<void> _confirmArchive(Notebook notebook) async {
    if (_archivingNotebookId != null ||
        _isArchiveRetryBlocked() ||
        !requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解绑情侣本？'),
        content: const Text('解绑后原本归档，双方仍可阅读，不能再写日记。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: LoveDayColors.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('解绑'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        epoch != ref.read(diarySessionEpochProvider)) {
      return;
    }
    await _performArchive(notebook);
  }

  Future<void> _performArchive(Notebook notebook) async {
    if (_archivingNotebookId != null ||
        _isArchiveRetryBlocked() ||
        !requireOnlineAction(context, ref)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    if (_archiveKey == null ||
        _archiveKeyNotebookId != notebook.id ||
        _archiveKeyVersion != notebook.version) {
      _archiveKey = CoupleIdempotencyKey.generate();
      _archiveKeyNotebookId = notebook.id;
      _archiveKeyVersion = notebook.version;
    }
    final key = _archiveKey!;
    setState(() {
      _archivingNotebookId = notebook.id;
      _archiveError = null;
      _archiveRetryAfterSeconds = null;
      _archiveRetryNotebook = null;
    });

    try {
      final archived = await ref
          .read(coupleRepositoryProvider)
          .archiveNotebook(
            id: notebook.id,
            version: notebook.version,
            idempotencyKey: key,
          );
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      setState(() {
        _notebooks = [
          for (final item in _notebooks)
            if (item.id == archived.id) archived else item,
        ];
        _archivingNotebookId = null;
        _archiveKey = null;
        _archiveKeyNotebookId = null;
        _archiveKeyVersion = null;
        _archiveError = null;
        _archiveRetryAfterSeconds = null;
        _archiveRetryBlockedUntil = null;
        _archiveRetryNotebook = null;
      });
      showActionToast(context, '已解绑，情侣本已归档');
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _handleArchiveError(error, notebook);
    }
  }

  void _handleArchiveError(ApiException error, Notebook notebook) {
    if (error.code == ApiErrorCode.notFound) {
      _archiveKey = null;
      _archiveKeyNotebookId = null;
      _archiveKeyVersion = null;
      setState(() {
        _notebooks = _notebooks
            .where((item) => item.id != notebook.id)
            .toList();
        _archivingNotebookId = null;
        _archiveError = null;
        _archiveRetryAfterSeconds = null;
        _archiveRetryBlockedUntil = null;
        _archiveRetryNotebook = null;
      });
      showActionToast(context, '情侣本已不可访问');
      _loadFirst(showInitial: false, notify: false);
      return;
    }
    if (error.code == ApiErrorCode.versionConflict) {
      _archiveKey = null;
      _archiveKeyNotebookId = null;
      _archiveKeyVersion = null;
      setState(() {
        _archivingNotebookId = null;
        _archiveError = null;
        _archiveRetryAfterSeconds = null;
        _archiveRetryBlockedUntil = null;
        _archiveRetryNotebook = null;
      });
      showActionToast(context, '内容已更新，请重新加载');
      _loadFirst(showInitial: false, notify: false);
      return;
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      _archiveKey = null;
      _archiveKeyNotebookId = null;
      _archiveKeyVersion = null;
    }
    if (!_keepIdempotencyKey(error)) {
      _archiveKey = null;
      _archiveKeyNotebookId = null;
      _archiveKeyVersion = null;
    }
    final retryAfterSeconds = error.retryAfterSeconds;
    setState(() {
      _archivingNotebookId = null;
      _archiveError = _archiveErrorMessage(error);
      _archiveRetryAfterSeconds = retryAfterSeconds;
      _archiveRetryBlockedUntil = retryAfterSeconds == null
          ? null
          : DateTime.now().add(Duration(seconds: retryAfterSeconds));
      if (retryAfterSeconds != null) {
        _archiveRetryAfterGeneration++;
      }
      _archiveRetryNotebook = _archiveShouldRetry(error) ? notebook : null;
    });
  }

  bool _isArchiveRetryBlocked() {
    final blockedUntil = _archiveRetryBlockedUntil;
    return blockedUntil != null && DateTime.now().isBefore(blockedUntil);
  }

  bool _isRetryBlocked(DateTime? blockedUntil) {
    return blockedUntil != null && DateTime.now().isBefore(blockedUntil);
  }

  bool _keepIdempotencyKey(ApiException error) {
    return error.isNetwork ||
        error.code == ApiErrorCode.internalError ||
        error.code == ApiErrorCode.rateLimited ||
        error.code == ApiErrorCode.serviceUnavailable;
  }

  bool _archiveShouldRetry(ApiException error) {
    return error.isNetwork ||
        error.code == ApiErrorCode.internalError ||
        error.code == ApiErrorCode.rateLimited ||
        error.code == ApiErrorCode.serviceUnavailable ||
        error.code == ApiErrorCode.idempotencyConflict;
  }

  String _inviteErrorMessage(ApiException error) {
    if (error.code == ApiErrorCode.internalError) {
      return '服务异常，生成结果未确认，请重试';
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      return '请求状态已变化，请重试';
    }
    return error.isNetwork ? '网络不可用，生成结果未确认，请重试' : error.message;
  }

  String _archiveErrorMessage(ApiException error) {
    if (error.code == ApiErrorCode.internalError) {
      return '服务异常，解绑结果未确认，请重试';
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      return '请求状态已变化，请重试解绑';
    }
    return error.isNetwork ? '网络不可用，解绑结果未确认，请重试' : error.message;
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: networkUnavailableMessage,
      isNetwork: true,
    );
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _retryLoadMore() {
    if (_moreError == null ||
        _isRetryBlocked(_retryBlockedUntil) ||
        _isRetryBlocked(_moreRetryBlockedUntil)) {
      return;
    }
    setState(() {
      _moreError = null;
      _moreRetryAfterSeconds = null;
      _moreRetryBlockedUntil = null;
    });
    _loadMore(notify: true);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    if (_scrollController.position.extentAfter < 280) {
      _loadMore();
    }
  }
}

class _NotebookCard extends StatelessWidget {
  const _NotebookCard({
    super.key,
    required this.notebook,
    required this.onOpen,
    this.busy = false,
    this.onArchive,
  });

  final Notebook notebook;
  final VoidCallback onOpen;
  final bool busy;
  final VoidCallback? onArchive;

  @override
  Widget build(BuildContext context) {
    final isPersonal = notebook.kind == NotebookKind.personal;
    final archived = notebook.status == NotebookStatus.archived;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: LoveDayColors.warmWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: LoveDayColors.outline.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Icon(
                    isPersonal ? Icons.book_outlined : Icons.favorite_outline,
                    color: LoveDayColors.purpleStrong,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isPersonal ? '个人本' : '情侣本',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (archived)
                    Text(
                      '已归档',
                      style: textTheme.bodySmall?.copyWith(
                        color: LoveDayColors.mutedInk,
                      ),
                    ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
          if (!isPersonal && !archived && onArchive != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: busy ? null : onArchive,
                  style: TextButton.styleFrom(
                    foregroundColor: LoveDayColors.error,
                  ),
                  child: Text(busy ? '正在解绑' : '解绑'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
