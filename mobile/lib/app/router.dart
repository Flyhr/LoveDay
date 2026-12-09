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

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (previous, next) {
    refresh.value++;
  });
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/auth',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;
      if (location == '/') {
        return auth.isAuthenticated ? '/diary' : '/auth';
      }
      if (auth.isAuthenticated) {
        final isDiaryRoute =
            location == '/diary' || location.startsWith('/diary/');
        if (location == '/account' || isDiaryRoute) {
          return null;
        }
        return '/diary';
      }
      return location == '/auth' ? null : '/auth';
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
        path: '/account',
        builder: (context, state) => const AccountPage(),
      ),
    ],
  );
});
