import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SessionStorageException implements Exception {
  const SessionStorageException();
}

class PendingRegistration {
  const PendingRegistration({
    required this.key,
    required this.challengeId,
    required this.savedAt,
  });

  final String key;
  final String challengeId;
  final DateTime savedAt;

  bool get isExpired =>
      DateTime.now().toUtc().difference(savedAt) >= const Duration(minutes: 10);
}

class SessionRecord {
  const SessionRecord({
    this.refreshToken,
    this.rotationPending = false,
    this.registration,
  });

  final String? refreshToken;
  final bool rotationPending;
  final PendingRegistration? registration;

  factory SessionRecord.fromJson(Map<String, Object?> json) {
    final rawRefresh = json['refreshToken'];
    final refreshToken = rawRefresh is String && rawRefresh.isNotEmpty
        ? rawRefresh
        : null;
    final rotationPending = json['rotationPending'] == true;

    PendingRegistration? registration;
    final rawRegistration = json['registration'];
    if (rawRegistration is Map) {
      final key = rawRegistration['key'];
      final challengeId = rawRegistration['challengeId'];
      final savedAt = rawRegistration['savedAt'];
      if (key is String &&
          key.length >= 16 &&
          key.length <= 128 &&
          challengeId is String &&
          challengeId.isNotEmpty &&
          savedAt is int) {
        registration = PendingRegistration(
          key: key,
          challengeId: challengeId,
          savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt, isUtc: true),
        );
      }
    }

    return SessionRecord(
      refreshToken: refreshToken,
      rotationPending: rotationPending,
      registration: registration,
    );
  }

  Map<String, Object?> toJson() => {
    if (refreshToken != null) 'refreshToken': refreshToken,
    'rotationPending': rotationPending,
    if (registration != null)
      'registration': {
        'key': registration!.key,
        'challengeId': registration!.challengeId,
        'savedAt': registration!.savedAt.millisecondsSinceEpoch,
      },
  };

  SessionRecord copyWith({String? refreshToken, bool? rotationPending}) {
    return SessionRecord(
      refreshToken: refreshToken ?? this.refreshToken,
      rotationPending: rotationPending ?? this.rotationPending,
      registration: registration,
    );
  }

  SessionRecord withRegistration(PendingRegistration value) {
    return SessionRecord(
      refreshToken: refreshToken,
      rotationPending: rotationPending,
      registration: value,
    );
  }

  SessionRecord withoutRegistration() {
    return SessionRecord(
      refreshToken: refreshToken,
      rotationPending: rotationPending,
    );
  }
}

class SessionStore {
  static const _recordKey = 'loveday.session.v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );

  Future<void> _queue = Future<void>.value();

  Future<SessionRecord> read() async {
    final record = await _readRecord();
    final registration = record.registration;
    if (registration != null && registration.isExpired) {
      return record.withoutRegistration();
    }
    return record;
  }

  Future<void> saveLogin(String refreshToken) {
    return _serialized(() async {
      await _writeRaw(
        SessionRecord(refreshToken: refreshToken, rotationPending: false),
      );
    });
  }

  Future<void> saveRefresh(String refreshToken) {
    return _serialized(() async {
      final current = await _readRecord();
      await _writeRaw(
        current.copyWith(refreshToken: refreshToken, rotationPending: false),
      );
    });
  }

  Future<void> markRotationPending() {
    return _serialized(() async {
      final current = await _readRecord();
      if (current.refreshToken == null) {
        throw const SessionStorageException();
      }
      await _writeRaw(current.copyWith(rotationPending: true));
    });
  }

  Future<void> clearRotationPending() {
    return _serialized(() async {
      final current = await _readRecord();
      if (!current.rotationPending) {
        return;
      }
      await _writeRaw(current.copyWith(rotationPending: false));
    });
  }

  Future<void> saveRegistration(PendingRegistration registration) {
    return _serialized(() async {
      final current = await _readRecord();
      await _writeRaw(current.withRegistration(registration));
    });
  }

  Future<void> clearRegistration() {
    return _serialized(() async {
      final current = await _readRecord();
      if (current.registration == null) {
        return;
      }
      await _writeRaw(current.withoutRegistration());
    });
  }

  Future<void> clearAll() {
    return _serialized(_deleteRaw);
  }

  Future<void> clearIfRefreshMatches(String refreshToken) {
    return _serialized(() async {
      final current = await _readRecord();
      if (current.refreshToken == refreshToken) {
        await _deleteRaw();
      }
    });
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<SessionRecord> _readRecord() async {
    final raw = await _readRaw();
    if (raw == null || raw.isEmpty) {
      return const SessionRecord();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const SessionRecord();
      }
      return SessionRecord.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } on Object {
      return const SessionRecord();
    }
  }

  Future<String?> _readRaw() async {
    try {
      return await _storage.read(key: _recordKey);
    } on PlatformException {
      throw const SessionStorageException();
    } on MissingPluginException {
      throw const SessionStorageException();
    }
  }

  Future<void> _writeRaw(SessionRecord record) async {
    try {
      await _storage.write(key: _recordKey, value: jsonEncode(record.toJson()));
    } on PlatformException {
      throw const SessionStorageException();
    } on MissingPluginException {
      throw const SessionStorageException();
    }
  }

  Future<void> _deleteRaw() async {
    try {
      await _storage.delete(key: _recordKey);
    } on PlatformException {
      throw const SessionStorageException();
    } on MissingPluginException {
      throw const SessionStorageException();
    }
  }
}
