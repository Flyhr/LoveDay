class CodeSent {
  const CodeSent({required this.challengeId, required this.expiresIn});

  final String challengeId;
  final int expiresIn;

  factory CodeSent.fromJson(Map<String, Object?> json) {
    final challengeId = json['challengeId'];
    final expiresIn = json['expiresIn'];
    if (challengeId is! String || challengeId.isEmpty || expiresIn != 600) {
      throw const FormatException('Invalid CodeSent response.');
    }
    return CodeSent(challengeId: challengeId, expiresIn: 600);
  }
}

class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresIn,
  });

  final String accessToken;
  final String refreshToken;
  final String tokenType;
  final int expiresIn;

  factory TokenPair.fromJson(Map<String, Object?> json) {
    final accessToken = json['accessToken'];
    final refreshToken = json['refreshToken'];
    final tokenType = json['tokenType'];
    final expiresIn = json['expiresIn'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        tokenType != 'Bearer' ||
        expiresIn != 900) {
      throw const FormatException('Invalid TokenPair response.');
    }
    return TokenPair(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: 'Bearer',
      expiresIn: 900,
    );
  }
}

class User {
  const User({
    required this.id,
    required this.email,
    required this.displayName,
    required this.version,
    required this.createdAt,
  });

  final String id;
  final String email;
  final String displayName;
  final int version;
  final DateTime createdAt;

  factory User.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final email = json['email'];
    final displayName = json['displayName'];
    final version = json['version'];
    final createdAt = json['createdAt'];
    if (id is! String ||
        id.isEmpty ||
        email is! String ||
        email.isEmpty ||
        displayName is! String ||
        version is! int ||
        version < 1 ||
        createdAt is! String) {
      throw const FormatException('Invalid User response.');
    }

    final parsedCreatedAt = DateTime.tryParse(createdAt);
    if (parsedCreatedAt == null) {
      throw const FormatException('Invalid User response.');
    }

    return User(
      id: id,
      email: email,
      displayName: displayName,
      version: version,
      createdAt: parsedCreatedAt,
    );
  }
}
