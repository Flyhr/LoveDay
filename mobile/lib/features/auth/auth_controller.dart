import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_requests.dart';
import 'auth_api.dart';
import 'auth_models.dart';
import 'session_store.dart';

enum AuthStatus { restoring, unauthenticated, authenticated, restoreFailure }

class AuthState {
  const AuthState({
    required this.status,
    this.user,
    this.isLoadingUser = false,
    this.userError,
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
  });

  const AuthState.restoring() : this(status: AuthStatus.restoring);

  const AuthState.unauthenticated({String? notice, bool? preserveLocalDrafts})
    : this(
        status: AuthStatus.unauthenticated,
        notice: notice,
        preserveLocalDrafts: preserveLocalDrafts,
      );

  const AuthState.authenticated({
    User? user,
    bool isLoadingUser = false,
    String? userError,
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

  final AuthStatus status;
  final User? user;
  final bool isLoadingUser;
  final String? userError;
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

  bool get isAuthenticated => status == AuthStatus.authenticated;
}

class AuthOperationResult {
  const AuthOperationResult._({
    required this.ok,
    this.message,
    this.retryAfterSeconds,
    this.emailTaken = false,
    this.idempotencyConflict = false,
    this.codeSent,
  });

  factory AuthOperationResult.success({CodeSent? codeSent}) {
    return AuthOperationResult._(ok: true, codeSent: codeSent);
  }

  factory AuthOperationResult.failure({
    required String message,
    int? retryAfterSeconds,
    bool emailTaken = false,
    bool idempotencyConflict = false,
  }) {
    return AuthOperationResult._(
      ok: false,
      message: message,
      retryAfterSeconds: retryAfterSeconds,
      emailTaken: emailTaken,
      idempotencyConflict: idempotencyConflict,
    );
  }

  final bool ok;
  final String? message;
  final int? retryAfterSeconds;
  final bool emailTaken;
  final bool idempotencyConflict;
  final CodeSent? codeSent;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final sharedApiClientProvider = Provider<ApiClient>((ref) {
  return ref.watch(authControllerProvider.notifier).apiClient;
});

class AuthController extends Notifier<AuthState> {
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

  @override
  AuthState build() {
    _config = ref.read(appConfigProvider);
    _store = ref.read(sessionStoreProvider);
    _apiClient = ApiClient(
      config: _config,
      readAccessToken: () => _accessToken,
      refreshAccessToken: _refreshAccessToken,
      onSessionRejected: _onSessionRejected,
    );
    _authApi = AuthApi(_apiClient);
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
        _discardSession(notice: '上次登录未完成，请重新登录');
        await _clearStorageBestEffort();
        return;
      }

      final refreshToken = record.refreshToken;
      if (refreshToken == null) {
        state = const AuthState.unauthenticated();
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
          state = AuthState.restoreFailure(
            message: error.message,
            retryAfterSeconds: error.retryAfterSeconds,
            retryAfterGeneration: _nextRetryAfterGeneration(
              error.retryAfterSeconds,
            ),
          );
          return;
        }
        final notice = error.code == ApiErrorCode.invalidRefreshToken
            ? '登录已失效，请重新登录'
            : error.isNetwork
            ? '网络异常，请重新登录'
            : '登录状态无法确认，请重新登录';
        await _endSession(
          notice: notice,
          epoch: epoch,
          preserveLocalDrafts: error.isNetwork,
        );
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
      state = const AuthState.authenticated();
      unawaited(loadMe());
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
      if (access == null) {
        await _endSession(notice: state.notice);
        return AuthOperationResult.success();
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
        if (epoch == _epoch && state.status == AuthStatus.authenticated) {
          final current = state;
          state = AuthState.authenticated(
            user: current.user,
            isLoadingUser: current.isLoadingUser,
            userError: current.userError,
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
      final notice = error.code == ApiErrorCode.invalidRefreshToken
          ? '登录已失效，请重新登录'
          : error.isNetwork
          ? '网络异常，请重新登录'
          : '登录状态无法确认，请重新登录';
      await _endSession(
        notice: notice,
        epoch: epoch,
        preserveLocalDrafts: error.isNetwork,
      );
      throw const ApiException.unauthenticated();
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
