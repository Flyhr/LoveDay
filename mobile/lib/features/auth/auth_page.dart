import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../drafts/draft_presentation.dart';
import '../drafts/draft_sync_controller.dart';
import 'auth_api.dart';
import 'auth_controller.dart';

enum _AuthMode { login, register, reset }

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key});

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();

  _AuthMode _mode = _AuthMode.login;
  bool _submitting = false;
  bool _sendingCode = false;
  String? _message;
  bool _messageIsError = true;
  String? _registerChallengeId;
  String? _resetChallengeId;
  int _registerChallengeEpoch = 0;
  DateTime? _submitBlockedUntil;
  DateTime? _resendBlockedUntil;
  Timer? _ticker;

  @override
  void dispose() {
    _registerChallengeEpoch++;
    _ticker?.cancel();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final drafts = ref.watch(draftSyncControllerProvider);
    if (auth.status == AuthStatus.restoring) {
      return _loadingScaffold('正在恢复登录状态', drafts: drafts);
    }
    if (auth.status == AuthStatus.restoreFailure) {
      return _restoreFailureScaffold(auth, drafts);
    }
    if (auth.isAuthenticated) {
      return _loadingScaffold('正在进入');
    }
    return _formScaffold(auth, drafts);
  }

  Widget _loadingScaffold(String semanticsLabel, {DraftSessionState? drafts}) {
    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: semanticsLabel,
                child: const CircularProgressIndicator(
                  color: LoveDayColors.purple,
                ),
              ),
              if (drafts?.canOpenDrafts == true) ...[
                const SizedBox(height: 16),
                const LocalDraftsButton(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _restoreFailureScaffold(AuthState auth, DraftSessionState drafts) {
    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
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
                  Text(
                    auth.restoreError ?? '服务暂时不可用，请稍后重试',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  RetryActionButton(
                    label: '重试',
                    primary: true,
                    retryAfterSeconds: auth.restoreRetryAfterSeconds,
                    retryAfterGeneration: auth.restoreRetryAfterGeneration,
                    onPressed: () {
                      ref
                          .read(authControllerProvider.notifier)
                          .restoreSession();
                    },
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

  Widget _formScaffold(AuthState auth, DraftSessionState drafts) {
    final isLogin = _mode == _AuthMode.login;
    final needsCode = !isLogin;
    final submitRemaining = _secondsUntil(_submitBlockedUntil);
    final resendRemaining = _secondsUntil(_resendBlockedUntil);
    final message = _message ?? auth.notice;
    final messageIsError = _message != null && _messageIsError;
    final busy = _submitting || _sendingCode;

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight > 64
                      ? constraints.maxHeight - 64
                      : 0,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: AutofillGroup(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              _titleForMode(),
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(
                                    color: LoveDayColors.purple,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextField(
                            controller: _email,
                            enabled: !busy,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(hintText: '输入邮箱'),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _password,
                            enabled: !busy,
                            obscureText: true,
                            textInputAction: isLogin
                                ? TextInputAction.done
                                : TextInputAction.next,
                            autofillHints: [
                              isLogin
                                  ? AutofillHints.password
                                  : AutofillHints.newPassword,
                            ],
                            autocorrect: false,
                            enableSuggestions: false,
                            onSubmitted: isLogin ? (_) => _submit() : null,
                            decoration: InputDecoration(
                              hintText: _passwordHintForMode(),
                            ),
                          ),
                          if (needsCode) ...[
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _code,
                                    enabled: !busy,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => _submit(),
                                    decoration: const InputDecoration(
                                      hintText: '输入验证码',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 56,
                                  ),
                                  child: TextButton(
                                    onPressed: busy || resendRemaining > 0
                                        ? null
                                        : _sendCode,
                                    child: _sendingCode
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: LoveDayColors.purpleStrong,
                                            ),
                                          )
                                        : Text(
                                            _sendButtonLabel(resendRemaining),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: busy || submitRemaining > 0
                                ? null
                                : _submit,
                            child: _submitting
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimary,
                                    ),
                                  )
                                : Text(_submitLabelForMode()),
                          ),
                          if (message != null) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                message,
                                style: TextStyle(
                                  color: messageIsError
                                      ? LoveDayColors.error
                                      : LoveDayColors.mutedInk,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: _secondaryActions(
                              busy,
                              auth.preserveLocalDrafts == true &&
                                  drafts.canOpenDrafts,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _secondaryActions(bool busy, bool canOpenDrafts) {
    final actions = <Widget>[];
    if (canOpenDrafts && _mode == _AuthMode.login) {
      actions.add(const LocalDraftsButton());
    }
    if (_mode == _AuthMode.login) {
      actions.addAll([
        TextButton(
          onPressed: busy ? null : () => _switchMode(_AuthMode.register),
          child: const Text('注册账号'),
        ),
        TextButton(
          onPressed: busy ? null : () => _switchMode(_AuthMode.reset),
          child: const Text('忘记密码'),
        ),
      ]);
      return actions;
    }
    actions.add(
      TextButton(
        onPressed: busy ? null : () => _switchMode(_AuthMode.login),
        child: const Text('返回登录'),
      ),
    );
    return actions;
  }

  String _titleForMode() {
    switch (_mode) {
      case _AuthMode.login:
        return '登录';
      case _AuthMode.register:
        return '注册';
      case _AuthMode.reset:
        return '重置密码';
    }
  }

  String _passwordHintForMode() {
    switch (_mode) {
      case _AuthMode.login:
        return '输入密码';
      case _AuthMode.register:
        return '设置密码';
      case _AuthMode.reset:
        return '输入新密码';
    }
  }

  String _submitLabelForMode() {
    switch (_mode) {
      case _AuthMode.login:
        return '登录';
      case _AuthMode.register:
        return '注册';
      case _AuthMode.reset:
        return '重置密码';
    }
  }

  bool _hasChallenge() {
    switch (_mode) {
      case _AuthMode.login:
        return false;
      case _AuthMode.register:
        return _registerChallengeId != null;
      case _AuthMode.reset:
        return _resetChallengeId != null;
    }
  }

  String _sendButtonLabel(int resendRemaining) {
    if (resendRemaining > 0) {
      return '$resendRemaining 秒后重发';
    }
    return _hasChallenge() ? '重新发送' : '发送验证码';
  }

  Future<void> _submit() async {
    if (_submitting) {
      return;
    }
    final email = _email.text.trim();
    final password = _password.text;
    final code = _code.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showError('请输入邮箱和密码');
      return;
    }
    if (_mode != _AuthMode.login && password.length < 10) {
      _showError('密码至少 10 位');
      return;
    }
    if (_mode != _AuthMode.login && code.isEmpty) {
      _showError('请输入验证码');
      return;
    }
    if (_mode == _AuthMode.reset && _resetChallengeId == null) {
      _showError('请先获取验证码');
      return;
    }

    setState(() {
      _submitting = true;
      _message = null;
    });

    final controller = ref.read(authControllerProvider.notifier);
    late final AuthOperationResult result;
    switch (_mode) {
      case _AuthMode.login:
        result = await controller.login(email: email, password: password);
        break;
      case _AuthMode.register:
        result = await controller.register(
          email: email,
          password: password,
          code: code,
        );
        break;
      case _AuthMode.reset:
        result = await controller.resetPassword(
          email: email,
          newPassword: password,
          code: code,
          challengeId: _resetChallengeId!,
        );
        break;
    }

    if (!mounted) {
      return;
    }

    if (result.ok) {
      if (_mode == _AuthMode.reset) {
        setState(() {
          _submitting = false;
          _mode = _AuthMode.login;
          _password.clear();
          _code.clear();
          _resetChallengeId = null;
          _message = '密码已重置，请登录';
          _messageIsError = false;
          _submitBlockedUntil = null;
          _resendBlockedUntil = null;
        });
        _cancelTickerIfIdle();
      } else {
        setState(() {
          _submitting = false;
        });
      }
      return;
    }

    setState(() {
      _submitting = false;
      _message = result.message ?? '请求失败，请重试';
      _messageIsError = true;
      final retryAfterSeconds = result.retryAfterSeconds;
      if (retryAfterSeconds != null) {
        _submitBlockedUntil = DateTime.now().add(
          Duration(seconds: retryAfterSeconds),
        );
      }
      if (result.emailTaken) {
        _registerChallengeEpoch++;
        _mode = _AuthMode.login;
        _password.clear();
        _code.clear();
        _registerChallengeId = null;
      }
      if (result.idempotencyConflict) {
        _registerChallengeEpoch++;
        _code.clear();
        _registerChallengeId = null;
      }
    });
    _startTicker();
  }

  Future<void> _sendCode() async {
    if (_sendingCode || _submitting) {
      return;
    }
    final email = _email.text.trim();
    if (email.isEmpty) {
      _showError('请输入邮箱');
      return;
    }

    final purpose = _mode == _AuthMode.reset
        ? CodePurpose.resetPassword
        : CodePurpose.register;
    setState(() {
      _sendingCode = true;
      _message = null;
    });

    final result = await ref
        .read(authControllerProvider.notifier)
        .requestCode(email: email, purpose: purpose);

    if (!mounted) {
      return;
    }

    if (result.ok && result.codeSent != null) {
      setState(() {
        _sendingCode = false;
        final challengeId = result.codeSent!.challengeId;
        if (purpose == CodePurpose.register) {
          _registerChallengeEpoch++;
          _registerChallengeId = challengeId;
        } else {
          _resetChallengeId = challengeId;
        }
        _message = '验证码请求已受理';
        _messageIsError = false;
        _resendBlockedUntil = DateTime.now().add(const Duration(seconds: 60));
        _submitBlockedUntil = null;
      });
      _startTicker();
      return;
    }

    setState(() {
      _sendingCode = false;
      _message = result.message ?? '请求失败，请重试';
      _messageIsError = true;
      final retryAfterSeconds = result.retryAfterSeconds;
      if (retryAfterSeconds != null) {
        _resendBlockedUntil = DateTime.now().add(
          Duration(seconds: retryAfterSeconds),
        );
      }
    });
    _startTicker();
  }

  void _switchMode(_AuthMode mode) {
    if (_submitting || _sendingCode || mode == _mode) {
      return;
    }
    final registerChallengeEpoch = ++_registerChallengeEpoch;
    setState(() {
      _mode = mode;
      _password.clear();
      _code.clear();
      _registerChallengeId = null;
      _resetChallengeId = null;
      _message = null;
      _messageIsError = true;
      _submitBlockedUntil = null;
      _resendBlockedUntil = null;
    });
    _ticker?.cancel();
    _ticker = null;
    if (mode == _AuthMode.register) {
      unawaited(_loadRegisterChallenge(registerChallengeEpoch));
    }
  }

  Future<void> _loadRegisterChallenge(int registerChallengeEpoch) async {
    final challengeId = await ref
        .read(authControllerProvider.notifier)
        .loadRegistrationChallengeId();
    if (!mounted ||
        registerChallengeEpoch != _registerChallengeEpoch ||
        _mode != _AuthMode.register ||
        _registerChallengeId != null ||
        challengeId == null) {
      return;
    }
    setState(() {
      _registerChallengeId = challengeId;
    });
  }

  void _showError(String message) {
    setState(() {
      _message = message;
      _messageIsError = true;
    });
  }

  int _secondsUntil(DateTime? until) {
    if (until == null) {
      return 0;
    }
    final remaining = until.difference(DateTime.now());
    if (remaining.isNegative || remaining == Duration.zero) {
      return 0;
    }
    return (remaining.inMilliseconds / 1000).ceil();
  }

  void _startTicker() {
    if (_ticker != null) {
      return;
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final submitRemaining = _secondsUntil(_submitBlockedUntil);
      final resendRemaining = _secondsUntil(_resendBlockedUntil);
      if (submitRemaining == 0 && resendRemaining == 0) {
        timer.cancel();
        _ticker = null;
      }
      setState(() {});
    });
  }

  void _cancelTickerIfIdle() {
    if (_secondsUntil(_submitBlockedUntil) > 0 ||
        _secondsUntil(_resendBlockedUntil) > 0) {
      return;
    }
    _ticker?.cancel();
    _ticker = null;
  }
}
