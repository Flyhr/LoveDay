class CoupleInvitation {
  const CoupleInvitation({required this.inviteCode, required this.expiresAt});

  factory CoupleInvitation.fromJson(Map<String, Object?> json) {
    final inviteCode = json['inviteCode'];
    if (inviteCode is! String ||
        inviteCode.length < 16 ||
        inviteCode.length > 128 ||
        !_inviteCodePattern.hasMatch(inviteCode)) {
      throw const FormatException('Invalid invite code.');
    }
    final expiresAt = json['expiresAt'];
    if (expiresAt is! String) {
      throw const FormatException('Invalid invitation expiry.');
    }
    final parsedExpiry = DateTime.tryParse(expiresAt);
    if (parsedExpiry == null) {
      throw const FormatException('Invalid invitation expiry.');
    }
    return CoupleInvitation(
      inviteCode: inviteCode,
      expiresAt: parsedExpiry.toUtc(),
    );
  }

  static final RegExp _inviteCodePattern = RegExp(r'^[A-Za-z0-9_-]+$');

  final String inviteCode;
  final DateTime expiresAt;
}
