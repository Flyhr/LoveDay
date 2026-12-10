import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../diary/diary_requests.dart';
import 'draft_models.dart';

class DraftKeyRecord {
  const DraftKeyRecord({
    required this.scope,
    required this.fileId,
    required this.key,
  });

  final DraftAccountScope scope;
  final String fileId;
  final String key;
}

class _DraftKeyIndex {
  _DraftKeyIndex(this.entries);

  final List<DraftKeyRecord> entries;
  bool dirty = false;

  DraftKeyRecord? find(DraftAccountScope scope) {
    for (final entry in entries) {
      if (entry.scope == scope) {
        return entry;
      }
    }
    return null;
  }
}

class DraftKeyStore {
  DraftKeyStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              storageNamespace: 'loveday.drafts.v1',
              resetOnError: false,
            ),
          );

  static const _recordKey = 'loveday.draft-keys.v1';
  static const _formatVersion = 1;

  final FlutterSecureStorage _storage;
  Future<void> _queue = Future<void>.value();

  Future<DraftKeyRecord> getOrCreate({
    required DraftAccountScope scope,
    required Future<Set<String>> Function() existingFileIds,
  }) {
    return _mutate((index) async {
      final existing = index.find(scope);
      if (existing != null) {
        return existing;
      }

      final files = await existingFileIds();
      final knownFileIds = index.entries.map((entry) => entry.fileId).toSet();
      if (files.any((fileId) => !knownFileIds.contains(fileId))) {
        throw const DraftStoreException(DraftStoreFailure.keyMissing);
      }

      late String fileId;
      do {
        fileId = newOpaqueToken(16);
      } while (index.entries.any((entry) => entry.fileId == fileId));

      final record = DraftKeyRecord(
        scope: scope,
        fileId: fileId,
        key: newOpaqueToken(32),
      );
      index.entries.add(record);
      index.dirty = true;
      return record;
    });
  }

  Future<T> _mutate<T>(Future<T> Function(_DraftKeyIndex index) action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final index = await _readIndex();
        final result = await action(index);
        if (index.dirty) {
          await _writeIndex(index);
        }
        completer.complete(result);
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<_DraftKeyIndex> _readIndex() async {
    String? raw;
    try {
      raw = await _storage.read(key: _recordKey);
    } on PlatformException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    } on MissingPluginException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }

    if (raw == null || raw.isEmpty) {
      return _DraftKeyIndex(<DraftKeyRecord>[]);
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Invalid draft key index.');
      }
      if (decoded['version'] != _formatVersion) {
        throw const FormatException('Invalid draft key index.');
      }
      final rawEntries = decoded['entries'];
      if (rawEntries is! List) {
        throw const FormatException('Invalid draft key index.');
      }

      final entries = <DraftKeyRecord>[];
      final fileIds = <String>{};
      final scopeKeys = <String>{};
      for (final rawEntry in rawEntries) {
        if (rawEntry is! Map) {
          throw const FormatException('Invalid draft key index.');
        }
        final apiOrigin = rawEntry['origin'];
        final accountId = rawEntry['accountId'];
        final fileId = rawEntry['fileId'];
        final key = rawEntry['key'];
        if (apiOrigin is! String ||
            accountId is! String ||
            fileId is! String ||
            key is! String ||
            !draftFileIdPattern.hasMatch(fileId) ||
            !draftKeyPattern.hasMatch(key) ||
            !fileIds.add(fileId)) {
          throw const FormatException('Invalid draft key index.');
        }
        final scope = DraftAccountScope.stored(
          apiOrigin: apiOrigin,
          accountId: accountId,
        );
        if (!scopeKeys.add(scope.key)) {
          throw const FormatException('Invalid draft key index.');
        }
        entries.add(DraftKeyRecord(scope: scope, fileId: fileId, key: key));
      }
      return _DraftKeyIndex(entries);
    } on DraftStoreException {
      rethrow;
    } on Object {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }
  }

  Future<void> _writeIndex(_DraftKeyIndex index) async {
    final raw = jsonEncode({
      'version': _formatVersion,
      'entries': [
        for (final entry in index.entries)
          {
            'origin': entry.scope.apiOrigin,
            'accountId': entry.scope.accountId,
            'fileId': entry.fileId,
            'key': entry.key,
          },
      ],
    });
    try {
      await _storage.write(key: _recordKey, value: raw);
    } on PlatformException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    } on MissingPluginException {
      throw const DraftStoreException(DraftStoreFailure.keyStorage);
    }
  }
}
