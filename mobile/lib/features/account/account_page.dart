import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../auth/auth_controller.dart';

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key, required this.navigation});

  final Widget navigation;

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  bool _loggingOut = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('设置')),
      bottomNavigationBar: widget.navigation,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _accountContent(auth)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (auth.logoutError != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        auth.logoutError!,
                        style: const TextStyle(color: LoveDayColors.error),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  RetryActionButton(
                    label: auth.logoutError != null ? '重试退出' : '退出登录',
                    primary: true,
                    busy: _loggingOut,
                    retryAfterSeconds: auth.logoutRetryAfterSeconds,
                    retryAfterGeneration: auth.logoutRetryAfterGeneration,
                    onPressed: _logout,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountContent(AuthState auth) {
    final user = auth.user;
    if (user == null) {
      if (auth.isLoadingUser) {
        return _centeredLoading();
      }
      if (auth.userError == null || auth.userNetworkError) {
        return Center(
          child: TextButton(
            onPressed: _retryProfile,
            child: const Text('加载账号资料'),
          ),
        );
      }
      return _profileError(auth);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (user.displayName.isNotEmpty)
            Text(
              user.displayName,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          if (user.displayName.isNotEmpty) const SizedBox(height: 8),
          Text(
            user.email,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: LoveDayColors.mutedInk),
          ),
          const SizedBox(height: 16),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.favorite_outline),
            title: const Text('情侣关系'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openNotebooks,
          ),
          if (auth.userError != null && !auth.userNetworkError) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                auth.userError!,
                style: const TextStyle(color: LoveDayColors.error),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: RetryActionButton(
                label: '重试',
                retryAfterSeconds: auth.userRetryAfterSeconds,
                retryAfterGeneration: auth.userRetryAfterGeneration,
                onPressed: _retryProfile,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _profileError(AuthState auth) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                auth.userError ?? '服务暂时不可用，请稍后重试',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              RetryActionButton(
                label: '重试',
                primary: true,
                retryAfterSeconds: auth.userRetryAfterSeconds,
                retryAfterGeneration: auth.userRetryAfterGeneration,
                onPressed: _retryProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _centeredLoading() {
    return Center(
      child: Semantics(
        label: '正在加载账号',
        child: const CircularProgressIndicator(color: LoveDayColors.purple),
      ),
    );
  }

  void _openNotebooks() {
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    context.push('/notebooks');
  }

  Future<void> _retryProfile() async {
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    await ref.read(authControllerProvider.notifier).loadMe();
    if (mounted && ref.read(authControllerProvider).userNetworkError) {
      showActionToast(context, networkUnavailableMessage);
    }
  }

  Future<void> _logout() async {
    if (_loggingOut || !requireOnlineAction(context, ref)) {
      return;
    }
    setState(() {
      _loggingOut = true;
    });
    try {
      final result = await ref.read(authControllerProvider.notifier).logout();
      if (mounted && result.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
    } finally {
      if (mounted) {
        setState(() {
          _loggingOut = false;
        });
      }
    }
  }
}
