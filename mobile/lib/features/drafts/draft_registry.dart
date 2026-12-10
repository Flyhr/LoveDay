import 'dart:async';
import 'dart:io';

import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

import 'draft_database.dart';
import 'draft_key_store.dart';
import 'draft_models.dart';
import 'draft_store.dart';

typedef DraftSupportDirectoryReader = Future<Directory> Function();

class DraftStoreRegistry {
  DraftStoreRegistry({
    DraftKeyStore? keyStore,
    DraftSupportDirectoryReader? supportDirectory,
  }) : _keyStore = keyStore ?? DraftKeyStore(),
       _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final DraftKeyStore _keyStore;
  final DraftSupportDirectoryReader _supportDirectory;
  final Map<String, DraftStore> _open = {};
  final Map<String, Future<DraftStore>> _opening = {};
  bool _closed = false;

  Future<DraftStore> open(DraftAccountScope scope) {
    if (_closed) {
      return Future<DraftStore>.error(
        StateError('DraftStoreRegistry is closed.'),
      );
    }
    final key = scope.key;
    final existing = _open[key];
    if (existing != null) {
      return Future<DraftStore>.value(existing);
    }
    final opening = _opening[key];
    if (opening != null) {
      return opening;
    }

    final future = _openScope(scope);
    _opening[key] = future;
    return future.whenComplete(() {
      if (identical(_opening[key], future)) {
        _opening.remove(key);
      }
    });
  }

  Future<void> close(DraftAccountScope scope) async {
    final store = _open.remove(scope.key);
    await store?.close();
  }

  Future<void> closeAll() async {
    _closed = true;
    final stores = _open.values.toList(growable: false);
    _open.clear();
    for (final store in stores) {
      await store.close();
    }
  }

  Future<DraftStore> _openScope(DraftAccountScope scope) async {
    DraftStore? store;
    try {
      final directory = await _draftsDirectory();
      final fileIds = await _listFileIds(directory);
      final keyRecord = await _keyStore.getOrCreate(
        scope: scope,
        existingFileIds: () async => fileIds,
      );
      final file = File(
        '${directory.path}${Platform.pathSeparator}'
        'draft_${keyRecord.fileId}.sqlite',
      );
      await _assertEncryptedHeader(file);
      final executor = NativeDatabase.createInBackground(
        file,
        setup: draftEncryptionSetup(keyRecord.key),
        readPool: 0,
      );
      final database = DraftDatabase(executor);
      store = DraftStore(database, scope);
      await store.initialize();
      await _assertEncryptedHeader(file);
      if (_closed) {
        await store.close();
        throw StateError('DraftStoreRegistry is closed.');
      }
      _open[scope.key] = store;
      return store;
    } on DraftStoreException {
      await _closeQuietly(store);
      rethrow;
    } on DriftRemoteException catch (error) {
      await _closeQuietly(store);
      final cause = error.remoteCause;
      if (cause is DraftStoreException) {
        throw cause;
      }
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    } on Object {
      await _closeQuietly(store);
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    }
  }

  Future<void> _closeQuietly(DraftStore? store) async {
    try {
      await store?.close();
    } on Object {
      // Cleanup must not mask the original open failure.
    }
  }

  Future<void> _assertEncryptedHeader(File file) async {
    if (!await file.exists()) {
      return;
    }
    final length = await file.length();
    if (length == 0) {
      return;
    }
    final handle = await file.open();
    try {
      final header = await handle.read(16);
      if (header.length != 16 || _isPlaintextSqliteHeader(header)) {
        throw const DraftStoreException(DraftStoreFailure.wrongKeyOrCorrupt);
      }
    } finally {
      await handle.close();
    }
  }

  bool _isPlaintextSqliteHeader(List<int> header) {
    const magic = <int>[
      0x53,
      0x51,
      0x4c,
      0x69,
      0x74,
      0x65,
      0x20,
      0x66,
      0x6f,
      0x72,
      0x6d,
      0x61,
      0x74,
      0x20,
      0x33,
      0x00,
    ];
    for (var index = 0; index < magic.length; index++) {
      if (header[index] != magic[index]) {
        return false;
      }
    }
    return true;
  }

  Future<Directory> _draftsDirectory() async {
    final base = await _supportDirectory();
    final directory = Directory('${base.path}${Platform.pathSeparator}drafts');
    await directory.create(recursive: true);
    return directory;
  }

  Future<Set<String>> _listFileIds(Directory directory) async {
    final result = <String>{};
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final name = entity.uri.pathSegments.last;
      if (!name.endsWith('.sqlite')) {
        continue;
      }
      if (!name.startsWith('draft_')) {
        throw const DraftStoreException(DraftStoreFailure.keyMissing);
      }
      final fileId = name.substring(6, name.length - 7);
      if (!draftFileIdPattern.hasMatch(fileId)) {
        throw const DraftStoreException(DraftStoreFailure.keyMissing);
      }
      result.add(fileId);
    }
    return result;
  }
}
