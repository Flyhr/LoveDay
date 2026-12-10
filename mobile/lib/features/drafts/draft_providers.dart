import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'draft_access_store.dart';
import 'draft_registry.dart';

final draftStoreRegistryProvider = Provider<DraftStoreRegistry>((ref) {
  final registry = DraftStoreRegistry();
  ref.onDispose(registry.closeAll);
  return registry;
});

final draftAccessStoreProvider = Provider<DraftAccessStore>((ref) {
  return DraftAccessStore();
});
