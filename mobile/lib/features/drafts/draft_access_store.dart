import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'draft_models.dart';

class DraftAccessRecord {
  const DraftAccessRecord({required this.scope, required this.unlocked});

  final DraftAccountScope scope;
  final bool unlocked;

  DraftAccessRecord copyWith({bool? unlocked}) {
    return DraftAccessRecord(scope: scope, unlocked: unlocked ?? this.unlocked);
  }
}

class DraftAccessStore {
  DraftAccessStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              storageNamespace: 'loveday.drafts.v1',
              resetOnError: false,
            ),
          );

  static const _recordKey = 'loveday.draft-access.v1';
  static const _formatVersion = 1;

  final FlutterSecureStorage _storage;
  Future<void> _queue = Future<void>.value();

  Future<DraftAccessRecord?> read() async {
    String? raw;
    try {
      raw = await _storage.read(key: _recordKey);
    } on PlatformException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    } on MissingPluginException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }
    if (raw == null || raw.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['version'] != _formatVersion) {
        return null;
      }
      final apiOrigin = decoded['origin'];
      final accountId = decoded['accountId'];
      final unlocked = decoded['unlocked'];
      if (apiOrigin is! String || accountId is! String || unlocked is! bool) {
        return null;
      }
      return DraftAccessRecord(
        scope: DraftAccountScope.stored(
          apiOrigin: apiOrigin,
          accountId: accountId,
        ),
        unlocked: unlocked,
      );
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<void> write({
    required DraftAccountScope scope,
    required bool unlocked,
  }) {
    return _serialized(() async {
      final raw = jsonEncode({
        'version': _formatVersion,
        'origin': scope.apiOrigin,
        'accountId': scope.accountId,
        'unlocked': unlocked,
      });
      try {
        await _storage.write(key: _recordKey, value: raw);
      } on PlatformException {
        throw const DraftStoreException(DraftStoreFailure.keyStorage);
      } on MissingPluginException {
        throw const DraftStoreException(DraftStoreFailure.keyStorage);
      }
    });
  }

  Future<DraftAccessRecord?> lock() {
    return _serialized(() async {
      final record = await _readRawForWrite();
      if (record == null) {
        return null;
      }
      await _writeRawForWrite(record.copyWith(unlocked: false));
      return record.copyWith(unlocked: false);
    });
  }

  Future<DraftAccessRecord?> _readRawForWrite() async {
    String? raw;
    try {
      raw = await _storage.read(key: _recordKey);
    } on PlatformException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    } on MissingPluginException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['version'] != _formatVersion) {
        return null;
      }
      final apiOrigin = decoded['origin'];
      final accountId = decoded['accountId'];
      final unlocked = decoded['unlocked'];
      if (apiOrigin is! String || accountId is! String || unlocked is! bool) {
        return null;
      }
      return DraftAccessRecord(
        scope: DraftAccountScope.stored(
          apiOrigin: apiOrigin,
          accountId: accountId,
        ),
        unlocked: unlocked,
      );
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _writeRawForWrite(DraftAccessRecord record) async {
    final raw = jsonEncode({
      'version': _formatVersion,
      'origin': record.scope.apiOrigin,
      'accountId': record.scope.accountId,
      'unlocked': record.unlocked,
    });
    try {
      await _storage.write(key: _recordKey, value: raw);
    } on PlatformException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    } on MissingPluginException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }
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
}
