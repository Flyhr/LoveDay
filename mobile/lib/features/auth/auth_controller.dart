import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_requests.dart';
import '../drafts/draft_models.dart';
import '../drafts/draft_providers.dart';
import 'auth_api.dart';
import 'auth_models.dart';
import 'session_store.dart';

enum AuthStatus {
  restoring,
  unauthenticated,
  authenticated,
  restoreFailure,
  localOnly,
}

class AuthState {
  const AuthState({
    required this.status,
    this.user,
    this.isLoadingUser = false,
    this.userError,
    this.userNetworkError = false,
    this.userRetryAfterSeconds,
    this.userRetryAfterGeneration,
    this.logoutError,
    this.logoutRetryAfterSeconds,
    this.logoutRetryAfterGeneration,
    this.notice,
    this.restoreError,
    this.restoreRetryAfterSeconds,
    this.restoreRetryAfterGeneration,
    this.preserveLocalDrafts,
    this.isReconnecting = false,
  });

  const AuthState.restoring() : this(status: AuthStatus.restoring);

  const AuthState.unauthenticated({
    String? notice,
    bool preserveLocalDrafts = false,
  }) : this(
         status: AuthStatus.unauthenticated,
         notice: notice,
         preserveLocalDrafts: preserveLocalDrafts,
       );

  const AuthState.authenticated({
    User? user,
    bool isLoadingUser = false,
    String? userError,
    bool userNetworkError = false,
    int? userRetryAfterSeconds,
    int? userRetryAfterGeneration,
    String? logoutError,
    int? logoutRetryAfterSeconds,
    int? logoutRetryAfterGeneration,
  }) : this(
         status: AuthStatus.authenticated,
         user: user,
         isLoadingUser: isLoadingUser,
         userError: userError,
         userNetworkError: userNetworkError,
         userRetryAfterSeconds: userRetryAfterSeconds,
         userRetryAfterGeneration: userRetryAfterGeneration,
         logoutError: logoutError,
         logoutRetryAfterSeconds: logoutRetryAfterSeconds,
         logoutRetryAfterGeneration: logoutRetryAfterGeneration,
       );

  const AuthState.restoreFailure({
    required String message,
    int? retryAfterSeconds,
    int? retryAfterGeneration,
  }) : this(
         status: AuthStatus.restoreFailure,
         restoreError: message,
         restoreRetryAfterSeconds: retryAfterSeconds,
         restoreRetryAfterGeneration: retryAfterGeneration,
       );

  /// 网络不可达时仅使用已确认归属的本地数据，不视为远程认证。
  const AuthState.localOnly({
    User? user,
    String? notice,
    bool isReconnecting = false,
  }) : this(
         status: AuthStatus.localOnly,
         user: user,
         notice: notice,
         isReconnecting: isReconnecting,
       );

  final AuthStatus status;
  final User? user;
  final bool isLoadingUser;
  final String? userError;
  final bool userNetworkError;
  final int? userRetryAfterSeconds;
  final int? userRetryAfterGeneration;
  final String? logoutError;
  final int? logoutRetryAfterSeconds;
  final int? logoutRetryAfterGeneration;
  final String? notice;
  final String? restoreError;
  final int? restoreRetryAfterSeconds;
  final int? restoreRetryAfterGeneration;
  final bool? preserveLocalDrafts;
  final bool isReconnecting;

  bool get isAuthenticated => status == AuthStatus.authenticated;
  bool get hasSession => isAuthenticated || status == AuthStatus.localOnly;
}

class AuthOperationResult {
  const AuthOperationResult._({
    required this.ok,
    this.message,
    this.retryAfterSeconds,
    this.emailTaken = false,
    this.idempotencyConflict = false,
    this.codeSent,
    this.isNetwork = false,
  });

  factory AuthOperationResult.success({CodeSent? codeSent}) {
    return AuthOperationResult._(ok: true, codeSent: codeSent);
  }

  factory AuthOperationResult.failure({
    required String message,
    int? retryAfterSeconds,
    bool emailTaken = false,
    bool idempotencyConflict = false,
    bool isNetwork = false,
  }) {
    return AuthOperationResult._(
      ok: false,
      message: message,
      retryAfterSeconds: retryAfterSeconds,
      emailTaken: emailTaken,
      idempotencyConflict: idempotencyConflict,
      isNetwork: isNetwork,
    );
  }

  final bool ok;
  final String? message;
  final int? retryAfterSeconds;
  final bool emailTaken;
  final bool idempotencyConflict;
  final CodeSent? codeSent;
  final bool isNetwork;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final sharedApiClientProvider = Provider<ApiClient>((ref) {
  return ref.watch(authControllerProvider.notifier).apiClient;
});

class AuthController extends Notifier<AuthState> {
  static const _probeInterval = Duration(seconds: 30);

  late final AppConfig _config;
  late final SessionStore _store;
  late final ApiClient _apiClient;
  late final AuthApi _authApi;

  String? _accessToken;
  Future<String>? _refreshFuture;
  Future<void>? _meFuture;
  PendingRegistration? _pendingRegistration;
  int _registrationEpoch = 0;
  int _retryAfterGeneration = 0;
  int _epoch = 0;
  bool _operationInProgress = false;
  bool _started = false;
  AppLifecycleListener? _lifecycle;
  Timer? _probeTimer;
  bool _foreground = true;
  bool _probeInFlight = false;
  Duration _probeDelay = _probeInterval;

  /// 已认证会话收到明确未发出的传输失败时通知当前离线写入状态，
  /// 由其在保持登录态的同时做前台可达性探测，避免清空编辑器输入。
  void Function()? onAuthenticatedTransportFailure;

  @override
  AuthState build() {
    _config = ref.read(appConfigProvider);
    _store = ref.read(sessionStoreProvider);
    _apiClient = ApiClient(
      config: _config,
      readAccessToken: () => state.isAuthenticated ? _accessToken : null,
      refreshAccessToken: _refreshAccessToken,
      onSessionRejected: _onSessionRejected,
      onTransportUnavailable: _onTransportUnavailable,
    );
    _authApi = AuthApi(_apiClient);
    _lifecycle = AppLifecycleListener(
      onResume: _handleLifecycleResume,
      onPause: _handleLifecyclePause,
      onHide: _handleLifecyclePause,
      onDetach: _handleLifecyclePause,
    );
    ref.onDispose(() {
      _probeTimer?.cancel();
      _lifecycle?.dispose();
    });
    if (!_started) {
      _started = true;
      Future<void>.microtask(restoreSession);
    }
    return const AuthState.restoring();
  }

  ApiClient get apiClient => _apiClient;

  Future<void> restoreSession() async {
    if (_operationInProgress) {
      return;
    }
    _operationInProgress = true;
    try {
      state = const AuthState.restoring();
      SessionRecord record;
      try {
        record = await _store.read();
      } on SessionStorageException {
        _discardSession(notice: '无法读取登录状态，请重新登录');
        return;
      }

      if (record.rotationPending) {
        // 轮换标记阻止重发旧令牌，回网后要求手动登录并保留本地草稿。
        if (await _probeHealth()) {
          _requireLoginAfterUnknownRotation();
        } else {
          _enterLocalOnly();
          _scheduleProbe();
        }
        return;
      }

      final refreshToken = record.refreshToken;
      if (refreshToken == null) {
        state = const AuthState.unauthenticated();
        return;
      }

      // 网络不可达时不尝试刷新，避免无谓消费令牌；只探测可达性。
      if (!await _probeHealth()) {
        _enterLocalOnly();
        _scheduleProbe();
        return;
      }

      final epoch = _epoch;
      try {
        await _rotateRefreshToken(refreshToken, epoch);
      } on ApiException catch (error) {
        if (epoch != _epoch) {
          return;
        }
        if (error.code == ApiErrorCode.rateLimited ||
            error.code == ApiErrorCode.serviceUnavailable) {
          await _clearRotationPendingBestEffort(
            refreshToken: refreshToken,
            epoch: epoch,
          );
          if (epoch == _epoch) {
            _enterLocalOnly();
            _setProbeDelay(error);
            _scheduleProbe();
          }
          return;
        }
        if (error.isNetwork) {
          await _handleUnknownRefresh(
            refreshToken: refreshToken,
            epoch: epoch,
            error: error,
          );
          return;
        }
        if (error.code == ApiErrorCode.invalidRefreshToken) {
          await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
          return;
        }
        // 服务器已可达但结果不明：保留轮换标记，不重发旧令牌。
        _enterLocalOnly(notice: '登录状态需要重新确认，请重新登录');
        _scheduleProbe();
        return;
      } on _StaleSession {
        return;
      } on SessionStorageException {
        await _endSession(notice: '无法安全保存登录状态，请重新登录', epoch: epoch);
        return;
      }

      if (epoch != _epoch) {
        return;
      }
      await _confirmRestoredAccount(epoch);
      if (state.status == AuthStatus.localOnly) {
        _scheduleProbe();
      }
    } finally {
      _operationInProgress = false;
    }
  }

  Future<AuthOperationResult> requestCode({
    required String email,
    required CodePurpose purpose,
  }) async {
    if (_operationInProgress) {
      return AuthOperationResult.failure(message: '操作进行中，请稍候');
    }

    try {
      final sent = await _authApi.requestCode(email: email, purpose: purpose);
      if (purpose == CodePurpose.register) {
        final pending = PendingRegistration(
          key: newOpaqueToken(24),
          challengeId: sent.challengeId,
          savedAt: DateTime.now().toUtc(),
        );
        final registrationEpoch = ++_registrationEpoch;
        try {
          await _store.saveRegistration(pending);
        } on SessionStorageException {
          return AuthOperationResult.failure(message: '无法保存注册状态，请重试');
        }
        if (registrationEpoch == _registrationEpoch) {
          _pendingRegistration = pending;
        }
      }
      return AuthOperationResult.success(codeSent: sent);
    } on ApiException catch (error) {
      return AuthOperationResult.failure(
        message: error.message,
        retryAfterSeconds: error.retryAfterSeconds,
      );
    }
  }

  Future<String?> loadRegistrationChallengeId() async {
    try {
      final pending = await _loadPendingRegistration();
      return pending?.challengeId;
    } on SessionStorageException {
      return null;
    }
  }

  Future<AuthOperationResult> register({
    required String email,
    required String password,
    required String code,
  }) {
    return _runAuthOperation(() async {
      PendingRegistration? pending;
      try {
        pending = await _loadPendingRegistration();
      } on SessionStorageException {
        return AuthOperationResult.failure(message: '无法读取注册状态，请重新获取验证码');
      }
      if (pending == null) {
        return AuthOperationResult.failure(message: '请先获取验证码');
      }

      final epoch = ++_epoch;
      TokenPair pair;
      try {
        pair = await _authApi.register(
          email: email,
          password: password,
          challengeId: pending.challengeId,
          code: code,
          idempotencyKey: pending.key,
        );
      } on ApiException catch (error) {
        if (error.code == ApiErrorCode.emailTaken) {
          await _clearPendingRegistration();
          return AuthOperationResult.failure(
            message: error.message,
            emailTaken: true,
          );
        }
        if (error.code == ApiErrorCode.idempotencyConflict) {
          await _clearPendingRegistration();
          return AuthOperationResult.failure(
            message: error.message,
            idempotencyConflict: true,
          );
        }
        rethrow;
      }

      final applied = await _applySession(pair, epoch);
      if (!applied) {
        return AuthOperationResult.failure(message: '无法安全保存登录状态，请重试');
      }
      _registrationEpoch++;
      _pendingRegistration = null;
      return AuthOperationResult.success();
    });
  }

  Future<AuthOperationResult> login({
    required String email,
    required String password,
  }) {
    return _runAuthOperation(() async {
      final epoch = ++_epoch;
      final pair = await _authApi.login(email: email, password: password);
      final applied = await _applySession(pair, epoch);
      if (!applied) {
        return AuthOperationResult.failure(message: '无法安全保存登录状态，请重试');
      }
      await _clearPendingRegistration();
      return AuthOperationResult.success();
    });
  }

  Future<AuthOperationResult> resetPassword({
    required String email,
    required String newPassword,
    required String code,
    required String challengeId,
  }) {
    return _runAuthOperation(() async {
      if (challengeId.isEmpty) {
        return AuthOperationResult.failure(message: '请先获取验证码');
      }
      final epoch = ++_epoch;
      await _authApi.resetPassword(
        email: email,
        newPassword: newPassword,
        challengeId: challengeId,
        code: code,
      );
      if (epoch == _epoch) {
        await _endSession(notice: '密码已重置，请登录', epoch: epoch);
      }
      return AuthOperationResult.success();
    });
  }

  Future<AuthOperationResult> logout() async {
    if (_operationInProgress) {
      return AuthOperationResult.failure(message: '操作进行中，请稍候');
    }
    _operationInProgress = true;
    try {
      final inFlightRefresh = _refreshFuture;
      if (inFlightRefresh != null) {
        try {
          await inFlightRefresh;
        } on ApiException {
          // The refresh failure is already reflected in the session state.
        } on SessionStorageException {
          // The refresh failure is already reflected in the session state.
        }
      }

      final access = _accessToken;
      if (!state.isAuthenticated || access == null) {
        return AuthOperationResult.failure(
          message: '网络不可用，请联网后重试',
          isNetwork: true,
        );
      }

      final epoch = _epoch;
      try {
        await _authApi.logout();
      } on ApiException catch (error) {
        if (error.statusCode == 401) {
          if (epoch == _epoch) {
            await _endSession(epoch: epoch);
          }
          return AuthOperationResult.success();
        }
        final message = _logoutFailureMessage(error);
        if (!error.isNetwork &&
            epoch == _epoch &&
            state.status == AuthStatus.authenticated) {
          final current = state;
          state = AuthState.authenticated(
            user: current.user,
            isLoadingUser: current.isLoadingUser,
            userError: current.userError,
            userNetworkError: current.userNetworkError,
            userRetryAfterSeconds: current.userRetryAfterSeconds,
            userRetryAfterGeneration: current.userRetryAfterGeneration,
            logoutError: message,
            logoutRetryAfterSeconds: error.retryAfterSeconds,
            logoutRetryAfterGeneration: _nextRetryAfterGeneration(
              error.retryAfterSeconds,
            ),
          );
        }
        return AuthOperationResult.failure(
          message: message,
          retryAfterSeconds: error.retryAfterSeconds,
          isNetwork: error.isNetwork,
        );
      }

      if (epoch == _epoch) {
        await _endSession(epoch: epoch);
      }
      return AuthOperationResult.success();
    } finally {
      _operationInProgress = false;
    }
  }

  Future<void> loadMe() async {
    if (state.status != AuthStatus.authenticated) {
      return;
    }
    final inFlight = _meFuture;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = _loadMeOnce();
    _meFuture = future;
    try {
      await future;
    } finally {
      if (identical(_meFuture, future)) {
        _meFuture = null;
      }
    }
  }

  Future<void> _loadMeOnce() async {
    final epoch = _epoch;
    final previous = state;
    if (previous.status != AuthStatus.authenticated) {
      return;
    }
    state = AuthState.authenticated(
      user: previous.user,
      isLoadingUser: true,
      logoutError: previous.logoutError,
      logoutRetryAfterSeconds: previous.logoutRetryAfterSeconds,
      logoutRetryAfterGeneration: previous.logoutRetryAfterGeneration,
    );

    try {
      final user = await _authApi.me();
      if (epoch != _epoch || state.status != AuthStatus.authenticated) {
        return;
      }
      final current = state;
      state = AuthState.authenticated(
        user: user,
        logoutError: current.logoutError,
        logoutRetryAfterSeconds: current.logoutRetryAfterSeconds,
        logoutRetryAfterGeneration: current.logoutRetryAfterGeneration,
      );
    } on ApiException catch (error) {
      if (epoch != _epoch || state.status != AuthStatus.authenticated) {
        return;
      }
      final current = state;
      state = AuthState.authenticated(
        user: current.user,
        userError: error.message,
        userNetworkError: error.isNetwork,
        userRetryAfterSeconds: error.retryAfterSeconds,
        userRetryAfterGeneration: _nextRetryAfterGeneration(
          error.retryAfterSeconds,
        ),
        logoutError: current.logoutError,
        logoutRetryAfterSeconds: current.logoutRetryAfterSeconds,
        logoutRetryAfterGeneration: current.logoutRetryAfterGeneration,
      );
    }
  }

  Future<AuthOperationResult> _runAuthOperation(
    Future<AuthOperationResult> Function() action,
  ) async {
    if (_operationInProgress) {
      return AuthOperationResult.failure(message: '操作进行中，请稍候');
    }
    _operationInProgress = true;
    try {
      return await action();
    } on ApiException catch (error) {
      return AuthOperationResult.failure(
        message: error.message,
        retryAfterSeconds: error.retryAfterSeconds,
      );
    } on SessionStorageException {
      return AuthOperationResult.failure(message: '无法安全保存登录状态，请重试');
    } finally {
      _operationInProgress = false;
    }
  }

  Future<bool> _applySession(TokenPair pair, int epoch) async {
    if (epoch != _epoch) {
      return false;
    }
    try {
      await _store.saveLogin(pair.refreshToken);
    } on SessionStorageException {
      await _endSession(notice: '无法安全保存登录状态，请重新登录', epoch: epoch);
      return false;
    }
    if (epoch != _epoch) {
      await _clearRefreshIfMatches(pair.refreshToken);
      return false;
    }
    _accessToken = pair.accessToken;
    state = const AuthState.authenticated();
    unawaited(loadMe());
    return true;
  }

  Future<String> _refreshAccessToken(String staleAccessToken) {
    final current = _accessToken;
    if (current == null) {
      return Future<String>.error(const ApiException.unauthenticated());
    }
    if (current != staleAccessToken) {
      return Future<String>.value(current);
    }

    final inFlight = _refreshFuture;
    if (inFlight != null) {
      return inFlight;
    }

    late final Future<String> tracked;
    tracked = _performRefresh().whenComplete(() {
      if (identical(_refreshFuture, tracked)) {
        _refreshFuture = null;
      }
    });
    _refreshFuture = tracked;
    return tracked;
  }

  Future<String> _performRefresh() async {
    final epoch = _epoch;
    SessionRecord record;
    try {
      record = await _store.read();
    } on SessionStorageException {
      await _endSession(notice: '无法读取登录状态，请重新登录', epoch: epoch);
      throw const ApiException.unauthenticated();
    }

    if (epoch != _epoch) {
      final current = _accessToken;
      if (current != null) {
        return current;
      }
      throw const ApiException.unauthenticated();
    }

    if (record.rotationPending) {
      _requireLoginAfterUnknownRotation();
      throw const ApiException.unauthenticated();
    }

    final refreshToken = record.refreshToken;
    if (refreshToken == null) {
      await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
      throw const ApiException.unauthenticated();
    }

    try {
      await _rotateRefreshToken(refreshToken, epoch);
      final current = _accessToken;
      if (current == null) {
        throw const ApiException.unauthenticated();
      }
      return current;
    } on ApiException catch (error) {
      if (epoch != _epoch) {
        final current = _accessToken;
        if (current != null) {
          return current;
        }
        throw const ApiException.unauthenticated();
      }
      if (error.code == ApiErrorCode.rateLimited ||
          error.code == ApiErrorCode.serviceUnavailable) {
        await _clearRotationPendingBestEffort(
          refreshToken: refreshToken,
          epoch: epoch,
        );
        rethrow;
      }
      if (error.isNetwork) {
        await _handleUnknownRefresh(
          refreshToken: refreshToken,
          epoch: epoch,
          error: error,
        );
        rethrow;
      }
      if (error.code == ApiErrorCode.invalidRefreshToken) {
        await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
        throw const ApiException.unauthenticated();
      }
      // 服务器可达但刷新结果不明：保留轮换标记与本地入口，不重发旧令牌。
      _enterLocalOnly(notice: '登录状态需要重新确认，请重新登录');
      _scheduleProbe();
      rethrow;
    } on _StaleSession {
      final current = _accessToken;
      if (current != null) {
        return current;
      }
      throw const ApiException.unauthenticated();
    } on SessionStorageException {
      await _endSession(notice: '无法安全保存登录状态，请重新登录', epoch: epoch);
      throw const ApiException.unauthenticated();
    }
  }

  Future<void> _rotateRefreshToken(String refreshToken, int epoch) async {
    if (epoch != _epoch) {
      throw const _StaleSession();
    }
    await _store.markRotationPending();
    if (epoch != _epoch) {
      await _clearRefreshIfMatches(refreshToken);
      throw const _StaleSession();
    }
    final pair = await _authApi.refresh(refreshToken);
    if (epoch != _epoch) {
      await _clearRefreshIfMatches(refreshToken);
      throw const _StaleSession();
    }
    await _store.saveRefresh(pair.refreshToken);
    if (epoch != _epoch) {
      await _clearRefreshIfMatches(pair.refreshToken);
      throw const _StaleSession();
    }
    _accessToken = pair.accessToken;
  }

  void _onSessionRejected(String failedAccessToken) {
    if (_accessToken != failedAccessToken) {
      return;
    }
    _discardSession(notice: '登录已失效，请重新登录');
    unawaited(_clearStorageBestEffort());
  }

  void _discardSession({String? notice, bool preserveLocalDrafts = false}) {
    _cancelProbe();
    _epoch++;
    _registrationEpoch++;
    _accessToken = null;
    _refreshFuture = null;
    _meFuture = null;
    _pendingRegistration = null;
    state = AuthState.unauthenticated(
      notice: notice,
      preserveLocalDrafts: preserveLocalDrafts,
    );
  }

  void _requireLoginAfterUnknownRotation() {
    _discardSession(notice: '登录状态需要重新确认，请重新登录', preserveLocalDrafts: true);
  }

  void _enterLocalOnly({String? notice}) {
    final user = state.user;
    _epoch++;
    _accessToken = null;
    _refreshFuture = null;
    _meFuture = null;
    _probeDelay = _probeInterval;
    state = AuthState.localOnly(user: user, notice: notice);
  }

  /// 已认证会话的受保护请求明确未发出（连接未建立）时通知本地写入状态
  /// 做前台探测；保持登录态与页面输入。迟到旧账号通知必须忽略。
  void _onTransportUnavailable(String failedAccessToken) {
    if (!_foreground || _accessToken != failedAccessToken) {
      return;
    }
    final user = state.user;
    if (state.status != AuthStatus.authenticated || user == null) {
      return;
    }
    onAuthenticatedTransportFailure?.call();
  }

  /// 供本地写入状态做无鉴权可达性探测。
  Future<bool> probeServerReachable() => _apiClient.probeHealth();

  Future<void> _handleUnknownRefresh({
    required String refreshToken,
    required int epoch,
    required ApiException error,
  }) async {
    if (epoch != _epoch) {
      return;
    }
    if (error.isDefinitelyNotSent) {
      try {
        await _store.clearRotationPending();
      } on SessionStorageException {
        // 标记保留只会让下一次刷新更保守，不会重发旧令牌。
      }
      _enterLocalOnly();
      _scheduleProbe();
      return;
    }
    // 请求可能已到达服务器：轮换标记保留，旧令牌不得重发。
    _enterLocalOnly(notice: '登录状态需要重新确认，请重新登录');
    _scheduleProbe();
  }

  Future<bool> _probeHealth() => _apiClient.probeHealth();

  /// 手动触发一次可达性探测；非本地模式时无操作。
  Future<void> probeConnection() async {
    if (state.status != AuthStatus.localOnly) {
      return;
    }
    _probeDelay = _probeInterval;
    _probeTimer?.cancel();
    _probeTimer = null;
    await _probeAndRecover();
  }

  void _scheduleProbe() {
    if (!_foreground || _probeTimer != null || _probeInFlight) {
      return;
    }
    _probeTimer = Timer(_probeDelay, () {
      _probeTimer = null;
      unawaited(_probeAndRecover());
    });
  }

  void _cancelProbe() {
    _probeTimer?.cancel();
    _probeTimer = null;
  }

  Future<void> _probeAndRecover() async {
    if (_probeInFlight ||
        state.status != AuthStatus.localOnly ||
        !_foreground) {
      return;
    }
    final epoch = _epoch;
    _probeInFlight = true;
    try {
      if (!await _probeHealth()) {
        _probeDelay = _probeInterval;
        return;
      }
      if (epoch != _epoch ||
          !_foreground ||
          state.status != AuthStatus.localOnly) {
        return;
      }
      SessionRecord record;
      try {
        record = await _store.read();
      } on SessionStorageException {
        await _endSession(notice: '无法读取登录状态，请重新登录', epoch: epoch);
        return;
      }
      if (epoch != _epoch ||
          !_foreground ||
          state.status != AuthStatus.localOnly) {
        return;
      }
      final refreshToken = record.refreshToken;
      if (record.rotationPending) {
        _requireLoginAfterUnknownRotation();
        return;
      }
      if (refreshToken == null) {
        await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
        return;
      }
      state = AuthState.localOnly(
        user: state.user,
        notice: state.notice,
        isReconnecting: true,
      );
      try {
        await _rotateRefreshToken(refreshToken, epoch);
      } on ApiException catch (error) {
        if (epoch != _epoch) {
          return;
        }
        if (error.isNetwork) {
          if (error.isDefinitelyNotSent) {
            try {
              await _store.clearRotationPending();
            } on SessionStorageException {
              // 保持保守，不重发未知结果。
            }
            _probeDelay = _probeInterval;
          }
          return;
        }
        if (error.code == ApiErrorCode.rateLimited ||
            error.code == ApiErrorCode.serviceUnavailable) {
          await _clearRotationPendingBestEffort(
            refreshToken: refreshToken,
            epoch: epoch,
          );
          if (epoch == _epoch) {
            _setProbeDelay(error);
          }
          return;
        }
        if (error.code == ApiErrorCode.invalidRefreshToken) {
          await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
          return;
        }
        _requireLoginAfterUnknownRotation();
        return;
      } on _StaleSession {
        return;
      } on SessionStorageException {
        await _endSession(notice: '无法安全保存登录状态，请重新登录', epoch: epoch);
        return;
      }
      if (epoch != _epoch) {
        return;
      }
      await _confirmRestoredAccount(epoch);
    } finally {
      _probeInFlight = false;
      if (epoch == _epoch && state.status == AuthStatus.localOnly) {
        if (state.isReconnecting) {
          state = AuthState.localOnly(user: state.user, notice: state.notice);
        }
        _scheduleProbe();
      }
    }
  }

  Future<void> _confirmRestoredAccount(int epoch) async {
    final verificationToken = _accessToken;
    if (verificationToken == null || epoch != _epoch) {
      return;
    }
    try {
      final user = await _authApi.me(verificationToken: verificationToken);
      if (epoch != _epoch) {
        return;
      }
      final access = await ref.read(draftAccessStoreProvider).read();
      if (epoch != _epoch) {
        return;
      }
      final scope = access?.scope;
      final expectedAccount =
          state.user?.id ??
          (access?.unlocked == true &&
                  scope?.apiOrigin == _config.apiOrigin.origin
              ? scope?.accountId
              : null);
      if (expectedAccount != null && expectedAccount != user.id) {
        await _endSession(notice: '请重新登录以确认账号', epoch: epoch);
        return;
      }
      _probeDelay = _probeInterval;
      _cancelProbe();
      state = AuthState.authenticated(user: user);
    } on ApiException catch (error) {
      if (epoch != _epoch) {
        return;
      }
      if (error.statusCode == 401) {
        await _endSession(notice: '登录已失效，请重新登录', epoch: epoch);
        return;
      }
      if (state.status != AuthStatus.localOnly) {
        _enterLocalOnly();
      }
      _setProbeDelay(error);
    } on DraftStoreException {
      await _endSession(notice: '无法确认本地账号，请重新登录', epoch: epoch);
    }
  }

  void _setProbeDelay(ApiException error) {
    final retryAfter = error.retryAfterSeconds;
    _probeDelay = retryAfter == null || retryAfter <= 0
        ? _probeInterval
        : Duration(seconds: retryAfter);
  }

  void _handleLifecycleResume() {
    _foreground = true;
    if (state.status == AuthStatus.localOnly) {
      _probeDelay = _probeInterval;
      _probeTimer?.cancel();
      _probeTimer = null;
      unawaited(_probeAndRecover());
    }
  }

  void _handleLifecyclePause() {
    _foreground = false;
    _probeTimer?.cancel();
    _probeTimer = null;
  }

  Future<void> _endSession({
    String? notice,
    int? epoch,
    bool preserveLocalDrafts = false,
  }) async {
    if (epoch != null && epoch != _epoch) {
      return;
    }
    _discardSession(notice: notice, preserveLocalDrafts: preserveLocalDrafts);
    await _clearStorageBestEffort();
  }

  Future<PendingRegistration?> _loadPendingRegistration() async {
    final cached = _pendingRegistration;
    if (cached != null && !cached.isExpired) {
      return cached;
    }

    final registrationEpoch = _registrationEpoch;
    final record = await _store.read();
    if (registrationEpoch != _registrationEpoch) {
      return null;
    }
    final pending = record.registration;
    if (pending == null || pending.isExpired) {
      _pendingRegistration = null;
      if (pending != null) {
        _registrationEpoch++;
        try {
          await _store.clearRegistration();
        } on SessionStorageException {
          // Expired metadata is ignored even if cleanup fails.
        }
      }
      return null;
    }
    _pendingRegistration = pending;
    return pending;
  }

  Future<void> _clearPendingRegistration() async {
    _registrationEpoch++;
    _pendingRegistration = null;
    try {
      await _store.clearRegistration();
    } on SessionStorageException {
      // The in-memory value is already cleared.
    }
  }

  Future<void> _clearStorageBestEffort() async {
    try {
      await _store.clearAll();
    } on SessionStorageException {
      // Local cleanup is best-effort; the server session is already invalid.
    }
  }

  Future<void> _clearRotationPendingBestEffort({
    required String refreshToken,
    required int epoch,
  }) async {
    try {
      await _store.clearRotationPending();
    } on SessionStorageException {
      // A remaining marker only prevents unsafe automatic refresh.
    }
    if (epoch != _epoch) {
      await _clearRefreshIfMatches(refreshToken);
    }
  }

  Future<void> _clearRefreshIfMatches(String refreshToken) async {
    try {
      await _store.clearIfRefreshMatches(refreshToken);
    } on SessionStorageException {
      // The next automatic refresh still sees the rotation marker.
    }
  }

  int? _nextRetryAfterGeneration(int? retryAfterSeconds) {
    if (retryAfterSeconds == null) {
      return null;
    }
    return ++_retryAfterGeneration;
  }

  String _logoutFailureMessage(ApiException error) {
    switch (error.code) {
      case ApiErrorCode.rateLimited:
        return '请求过于频繁，服务器尚未确认退出，请稍后重试';
      case ApiErrorCode.serviceUnavailable:
        return '服务暂时不可用，服务器尚未确认退出，请稍后重试';
      default:
        return error.isNetwork ? '网络不可用，服务器尚未确认退出，请重试' : '服务器尚未确认退出，请重试';
    }
  }
}

class _StaleSession implements Exception {
  const _StaleSession();
}
