import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show Center, CircularProgressIndicator, Scaffold, Semantics;

import '../features/account/account_page.dart';
import '../features/auth/auth_controller.dart';
import '../features/auth/auth_page.dart';
import '../features/couple/couple_calendar_page.dart';
import '../features/couple/couple_entry_detail_page.dart';
import '../features/couple/couple_entry_editor_page.dart';
import '../features/couple/couple_notebook_page.dart';
import '../features/diary/diary_calendar_page.dart';
import '../features/diary/diary_detail_page.dart';
import '../features/diary/diary_editor_page.dart';
import '../features/diary/diary_format.dart';
import '../features/diary/diary_page.dart';
import '../features/diary/deleted_entries_page.dart';
import '../features/drafts/draft_editor_page.dart';
import '../features/drafts/draft_list_page.dart';
import '../features/drafts/draft_sync_controller.dart';
import '../features/notebooks/notebooks_page.dart';
import 'home_page.dart';

/// 纯路由决策，便于覆盖冷启动、401 重登与本地模式的状态序列。
String? resolveRouteRedirect({
  required bool authenticated,
  required bool localOnly,
  required bool canOpenDrafts,
  required String location,
  bool restoring = false,
}) {
  if (restoring) {
    return location == '/startup' ? null : '/startup';
  }
  final isDraftsRoute =
      location == '/drafts' || location.startsWith('/drafts/');
  if (authenticated || localOnly) {
    if (location == '/account') {
      return '/settings';
    }
    if (location == '/home' ||
        location == '/settings' ||
        location == '/notebooks' ||
        location.startsWith('/couple/') ||
        location == '/diary' ||
        location.startsWith('/diary/') ||
        isDraftsRoute) {
      return null;
    }
    return '/home';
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
    initialLocation: '/startup',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final drafts = ref.read(draftSyncControllerProvider);
      return resolveRouteRedirect(
        authenticated: auth.isAuthenticated,
        localOnly: auth.status == AuthStatus.localOnly,
        canOpenDrafts:
            drafts.canOpenDrafts &&
            (auth.status != AuthStatus.unauthenticated ||
                auth.preserveLocalDrafts == true),
        location: state.matchedLocation,
        restoring: auth.status == AuthStatus.restoring,
      );
    },
    routes: [
      GoRoute(
        path: '/startup',
        builder: (context, state) => Scaffold(
          body: Center(
            child: Semantics(
              label: '正在恢复登录状态',
              child: const CircularProgressIndicator(),
            ),
          ),
        ),
      ),
      GoRoute(path: '/auth', builder: (context, state) => const AuthPage()),
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            const HomePage(navigation: MainNavigation(selectedIndex: 0)),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) =>
            const AccountPage(navigation: MainNavigation(selectedIndex: 1)),
      ),
      GoRoute(path: '/diary', builder: (context, state) => const DiaryPage()),
      GoRoute(
        path: '/notebooks',
        builder: (context, state) => const NotebooksPage(),
      ),
      GoRoute(
        path: '/couple/:id/entries/:entryId/edit',
        builder: (context, state) => CoupleEntryEditorPage(
          notebookId: state.pathParameters['id']!,
          entryId: state.pathParameters['entryId']!,
        ),
      ),
      GoRoute(
        path: '/couple/:id/entries/:entryId',
        builder: (context, state) => CoupleEntryDetailPage(
          notebookId: state.pathParameters['id']!,
          entryId: state.pathParameters['entryId']!,
        ),
      ),
      GoRoute(
        path: '/couple/:id/calendar',
        builder: (context, state) =>
            CoupleCalendarPage(notebookId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/couple/:id/new',
        builder: (context, state) => CoupleEntryEditorPage(
          notebookId: state.pathParameters['id']!,
          initialDate: tryParseIsoDate(state.uri.queryParameters['date']),
        ),
      ),
      GoRoute(
        path: '/couple/:id/deleted',
        builder: (context, state) =>
            DeletedEntriesPage(notebookId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/couple/:id',
        builder: (context, state) =>
            CoupleNotebookPage(notebookId: state.pathParameters['id']!),
      ),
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
      GoRoute(path: '/account', redirect: (context, state) => '/settings'),
    ],
  );
});
