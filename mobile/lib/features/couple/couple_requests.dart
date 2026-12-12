import '../diary/diary_requests.dart';

class CoupleIdempotencyKey {
  const CoupleIdempotencyKey._(this.value);

  factory CoupleIdempotencyKey.generate() {
    return CoupleIdempotencyKey._(newOpaqueToken(24));
  }

  final String value;
}
