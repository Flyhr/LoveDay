import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_controller.dart';
import '../features/drafts/draft_sync_controller.dart';

const networkUnavailableMessage = '网络不可用，请联网后重试';

bool requireOnlineAction(
  BuildContext context,
  WidgetRef ref, {
  bool notify = true,
}) {
  final auth = ref.read(authControllerProvider);
  if (auth.isReconnecting) {
    if (notify) {
      showActionToast(context, '正在恢复连接，请稍后重试');
    }
    return false;
  }
  if (!auth.isAuthenticated ||
      ref.read(draftSyncControllerProvider.notifier).transportUnavailable) {
    if (notify) {
      showActionToast(context, networkUnavailableMessage);
    }
    return false;
  }
  return true;
}

void showActionToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}
