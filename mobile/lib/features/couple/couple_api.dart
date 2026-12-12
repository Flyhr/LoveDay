import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../auth/auth_controller.dart';
import '../diary/diary_models.dart';
import 'couple_models.dart';
import 'couple_requests.dart';

final coupleApiProvider = Provider<CoupleApi>((ref) {
  return CoupleApi(ref.watch(sharedApiClientProvider));
});

class CoupleApi {
  CoupleApi(this._client);

  final ApiClient _client;

  Future<CoupleInvitation> createInvitation({
    required CoupleIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'couple/invitations',
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(CoupleInvitation.fromJson, json);
  }

  Future<Notebook> acceptInvitation({
    required String inviteCode,
    required CoupleIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'couple/invitations/accept',
      body: {'inviteCode': inviteCode},
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(Notebook.fromJson, json);
  }

  Future<Notebook> archiveNotebook({
    required String id,
    required int version,
    required CoupleIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'notebooks/${Uri.encodeComponent(id)}/archive',
      queryParameters: {'version': '$version'},
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(Notebook.fromJson, json);
  }

  T _parse<T>(
    T Function(Map<String, Object?>) parser,
    Map<String, Object?> json,
  ) {
    try {
      return parser(json);
    } on FormatException {
      throw const ApiException(
        code: ApiErrorCode.invalidResponse,
        message: '服务返回异常，请稍后重试',
      );
    }
  }
}
