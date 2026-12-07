import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../features/auth/session_store.dart';

final appConfigProvider = Provider<AppConfig>((ref) {
  throw StateError('AppConfig was not provided.');
});

final sessionStoreProvider = Provider<SessionStore>((ref) {
  return SessionStore();
});
