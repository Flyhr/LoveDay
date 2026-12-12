import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../diary/diary_models.dart';
import 'couple_api.dart';
import 'couple_models.dart';
import 'couple_requests.dart';

final coupleRepositoryProvider = Provider<CoupleRepository>((ref) {
  return CoupleRepository(ref.watch(coupleApiProvider));
});

class CoupleRepository {
  CoupleRepository(this._api);

  final CoupleApi _api;

  Future<CoupleInvitation> createInvitation({
    required CoupleIdempotencyKey idempotencyKey,
  }) {
    return _api.createInvitation(idempotencyKey: idempotencyKey);
  }

  Future<Notebook> acceptInvitation({
    required String inviteCode,
    required CoupleIdempotencyKey idempotencyKey,
  }) {
    return _api.acceptInvitation(
      inviteCode: inviteCode,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<Notebook> archiveNotebook({
    required String id,
    required int version,
    required CoupleIdempotencyKey idempotencyKey,
  }) {
    return _api.archiveNotebook(
      id: id,
      version: version,
      idempotencyKey: idempotencyKey,
    );
  }
}
