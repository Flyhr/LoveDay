import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';

final diarySessionEpochProvider = NotifierProvider<DiarySessionEpoch, int>(
  DiarySessionEpoch.new,
);

class DiarySessionEpoch extends Notifier<int> {
  @override
  int build() {
    ref.listen(authControllerProvider, (previous, next) {
      final previousAccount = previous?.user?.id;
      final nextAccount = next.user?.id;
      if (previous?.hasSession != next.hasSession ||
          (previousAccount != null &&
              nextAccount != null &&
              previousAccount != nextAccount)) {
        state++;
      }
    });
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
