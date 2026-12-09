import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';

final diarySessionEpochProvider = NotifierProvider<DiarySessionEpoch, int>(
  DiarySessionEpoch.new,
);

class DiarySessionEpoch extends Notifier<int> {
  @override
  int build() {
    ref.listen<AuthStatus>(
      authControllerProvider.select((state) => state.status),
      (previous, next) {
        if (previous == next) {
          return;
        }
        if (previous == AuthStatus.authenticated ||
            next == AuthStatus.authenticated) {
          state = state + 1;
        }
      },
    );
    return 0;
  }
}

final diaryRevisionProvider = NotifierProvider<DiaryRevision, int>(
  DiaryRevision.new,
);

class DiaryRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() {
    state = state + 1;
  }
}
