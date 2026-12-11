import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/account/account_page.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_page.dart';
import '../features/diary/diary_calendar_page.dart';
import '../features/diary/diary_detail_page.dart';
import '../features/diary/diary_editor_page.dart';
import '../features/diary/diary_format.dart';
import '../features/diary/diary_page.dart';
import '../features/diary/deleted_entries_page.dart';
import '../features/drafts/draft_editor_page.dart';
import '../features/drafts/draft_list_page.dart';
import '../features/drafts/draft_sync_controller.dart';

/// 纯路由决策，便于覆盖冷启动、401 重登与本地模式的状态序列。
String? resolveRouteRedirect({
  required bool authenticated,
  required bool localOnly,
  required bool canOpenDrafts,
  required String location,
}) {
  final isDraftsRoute =
      location == '/drafts' || location.startsWith('/drafts/');
  final isDiaryRoute = location == '/diary' || location.startsWith('/diary/');
  if (location == '/') {
    if (authenticated) {
      return '/diary';
    }
    return localOnly && canOpenDrafts ? '/diary' : '/auth';
  }
  if (authenticated) {
    if (location == '/account' || isDiaryRoute || isDraftsRoute) {
      return null;
    }
    return '/diary';
  }
  if (localOnly) {
    if (!canOpenDrafts) {
      return '/auth';
    }
    if (isDraftsRoute) {
      return null;
    }
    // 最近删除只有服务端数据与恢复动作，本地模式不开放入口。
    if (location == '/diary/deleted') {
      return '/diary';
    }
    if (isDiaryRoute) {
      return null;
    }
    // 草稿库异步就绪后，初始 /auth 与账号入口回到本地时间线。
    return '/diary';
  }
  if (isDraftsRoute && canOpenDrafts) {
    return null;
  }
  return location == '/auth' ? null : '/auth';
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (previous, next) {
    refresh.value++;
  });
  ref.listen(draftSyncControllerProvider, (previous, next) {
    if (previous?.canOpenDrafts != next.canOpenDrafts ||
        previous?.status != next.status) {
      refresh.value++;
    }
  });
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/auth',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final drafts = ref.read(draftSyncControllerProvider);
      return resolveRouteRedirect(
        authenticated: auth.isAuthenticated,
        localOnly: auth.status == AuthStatus.localOnly,
        canOpenDrafts: drafts.canOpenDrafts,
        location: state.matchedLocation,
      );
    },
    routes: [
      GoRoute(path: '/auth', builder: (context, state) => const AuthPage()),
      GoRoute(path: '/diary', builder: (context, state) => const DiaryPage()),
      GoRoute(
        path: '/diary/new',
        builder: (context, state) => DiaryEditorPage(
          initialDate: tryParseIsoDate(state.uri.queryParameters['date']),
        ),
      ),
      GoRoute(
        path: '/diary/calendar',
        builder: (context, state) => const DiaryCalendarPage(),
      ),
      GoRoute(
        path: '/diary/deleted',
        builder: (context, state) => const DeletedEntriesPage(),
      ),
      GoRoute(
        path: '/diary/:id/edit',
        builder: (context, state) =>
            DiaryEditorPage(entryId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/diary/:id',
        builder: (context, state) =>
            DiaryDetailPage(entryId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/drafts',
        builder: (context, state) => const DraftListPage(),
      ),
      GoRoute(
        path: '/drafts/new',
        builder: (context, state) => DraftEditorPage(
          initialDate: tryParseIsoDate(state.uri.queryParameters['date']),
        ),
      ),
      GoRoute(
        path: '/drafts/:id',
        builder: (context, state) =>
            DraftEditorPage(draftId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/account',
        builder: (context, state) => const AccountPage(),
      ),
    ],
  );
});
