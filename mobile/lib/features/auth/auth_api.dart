import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import 'auth_models.dart';

enum CodePurpose {
  register('REGISTER'),
  resetPassword('RESET_PASSWORD');

  const CodePurpose(this.wireValue);

  final String wireValue;
}

class AuthApi {
  AuthApi(this._client);

  final ApiClient _client;

  Future<CodeSent> requestCode({
    required String email,
    required CodePurpose purpose,
  }) async {
    final json = await _client.postJson(
      'auth/codes',
      body: {'email': email.trim(), 'purpose': purpose.wireValue},
      authenticated: false,
      allowRefresh: false,
    );
    return _parse(CodeSent.fromJson, json);
  }

  Future<TokenPair> register({
    required String email,
    required String password,
    required String challengeId,
    required String code,
    required String idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'auth/register',
      body: {
        'email': email.trim(),
        'password': password,
        'challengeId': challengeId.trim(),
        'code': code.trim(),
      },
      authenticated: false,
      allowRefresh: false,
      headers: {'Idempotency-Key': idempotencyKey},
    );
    return _parse(TokenPair.fromJson, json);
  }

  Future<TokenPair> login({
    required String email,
    required String password,
  }) async {
    final json = await _client.postJson(
      'auth/login',
      body: {'email': email.trim(), 'password': password},
      authenticated: false,
      allowRefresh: false,
    );
    return _parse(TokenPair.fromJson, json);
  }

  Future<TokenPair> refresh(String refreshToken) async {
    final json = await _client.postJson(
      'auth/refresh',
      body: {'refreshToken': refreshToken},
      authenticated: false,
      allowRefresh: false,
    );
    return _parse(TokenPair.fromJson, json);
  }

  Future<void> logout() {
    return _client.postNoContent('auth/logout');
  }

  Future<void> resetPassword({
    required String email,
    required String newPassword,
    required String challengeId,
    required String code,
  }) {
    return _client.postNoContent(
      'auth/password/reset',
      body: {
        'email': email.trim(),
        'newPassword': newPassword,
        'challengeId': challengeId.trim(),
        'code': code.trim(),
      },
      authenticated: false,
      allowRefresh: false,
    );
  }

  Future<User> me({String? verificationToken}) async {
    final json = await _client.getJson(
      'me',
      authenticated: verificationToken == null,
      headers: verificationToken == null
          ? null
          : {'Authorization': 'Bearer $verificationToken'},
    );
    return _parse(User.fromJson, json);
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
