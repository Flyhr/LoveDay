import 'dart:convert';

import 'draft_database.dart';

final RegExp draftFileIdPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');
final RegExp draftKeyPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
final RegExp _forbiddenAccountIdCharacters = RegExp(r'[\x00-\x1f\x7f]');

class DraftAccountScope {
  const DraftAccountScope._({required this.apiOrigin, required this.accountId});

  factory DraftAccountScope.confirmed({
    required Uri apiOrigin,
    required String accountId,
  }) {
    if (!apiOrigin.hasScheme ||
        apiOrigin.host.isEmpty ||
        apiOrigin.userInfo.isNotEmpty ||
        apiOrigin.hasQuery ||
        apiOrigin.hasFragment ||
        (apiOrigin.path.isNotEmpty && apiOrigin.path != '/') ||
        (apiOrigin.hasPort && (apiOrigin.port < 1 || apiOrigin.port > 65535)) ||
        (apiOrigin.scheme != 'https' && apiOrigin.scheme != 'http') ||
        accountId.isEmpty ||
        accountId.trim() != accountId ||
        accountId.length > 128 ||
        _forbiddenAccountIdCharacters.hasMatch(accountId)) {
      throw ArgumentError('Invalid draft account scope.');
    }
    final origin = apiOrigin.origin;
    if (Uri.tryParse(origin)?.origin != origin) {
      throw ArgumentError('Invalid draft account scope.');
    }
    return DraftAccountScope._(apiOrigin: origin, accountId: accountId);
  }

  factory DraftAccountScope.stored({
    required String apiOrigin,
    required String accountId,
  }) {
    final parsed = Uri.tryParse(apiOrigin);
    if (parsed == null) {
      throw const FormatException('Invalid draft account scope.');
    }
    final scope = DraftAccountScope.confirmed(
      apiOrigin: parsed,
      accountId: accountId,
    );
    if (scope.apiOrigin != apiOrigin) {
      throw const FormatException('Invalid draft account scope.');
    }
    return scope;
  }

  final String apiOrigin;
  final String accountId;

  String get key => '$apiOrigin\u0000$accountId';

  @override
  bool operator ==(Object other) {
    return other is DraftAccountScope && other.key == key;
  }

  @override
  int get hashCode => key.hashCode;
}

class DraftSyncSnapshot {
  const DraftSyncSnapshot({
    required this.operation,
    required this.notebookId,
    required this.recordDate,
    required this.title,
    required this.body,
    required this.entryId,
    required this.baseVersion,
  });

  final DraftSyncOperation operation;
  final String notebookId;
  final String recordDate;
  final String title;
  final String body;
  final String? entryId;
  final int? baseVersion;

  String encode() => jsonEncode(_toJson());

  Map<String, Object?> _toJson() {
    final requestBody = <String, Object?>{};
    late final String method;
    late final String path;
    if (operation == DraftSyncOperation.create) {
      method = 'POST';
      path = 'entries';
      requestBody.addAll({
        'notebookId': notebookId,
        'recordDate': recordDate,
        'title': title,
        'body': body,
        'mediaIds': const <String>[],
      });
    } else {
      final target = entryId;
      final version = baseVersion;
      if (target == null || version == null) {
        throw StateError('Update draft is missing its entry target.');
      }
      method = 'PUT';
      path = 'entries/${Uri.encodeComponent(target)}';
      requestBody.addAll({
        'recordDate': recordDate,
        'title': title,
        'body': body,
        'mediaIds': const <String>[],
        'version': version,
      });
    }
    return {
      'operation': operation.name,
      'method': method,
      'path': path,
      'entryId': entryId,
      'baseVersion': baseVersion,
      'body': requestBody,
    };
  }
}

class DraftSaveResult {
  const DraftSaveResult({required this.draft, required this.pendingItem});

  final Draft draft;
  final PendingSyncItem pendingItem;
}

/// 「保存草稿并同步」流程的结果，由两个编辑器页共用。
sealed class DraftSaveOutcome {
  const DraftSaveOutcome();
}

/// 已保存并完成同步；草稿与待同步项均已清除。
final class DraftSaveSynced extends DraftSaveOutcome {
  const DraftSaveSynced();
}

/// 已保存；同步后草稿仍在（等待重试或人工核对）。
final class DraftSaveStillPending extends DraftSaveOutcome {
  const DraftSaveStillPending({required this.draft, required this.pending});

  final Draft draft;
  final PendingSyncItem? pending;
}

/// 已保存；当前离线，未触发同步。
final class DraftSaveOffline extends DraftSaveOutcome {
  const DraftSaveOffline();
}

/// 未能保存或流程中止，message 为面向用户的提示。
final class DraftSaveMessage extends DraftSaveOutcome {
  const DraftSaveMessage(this.message);

  final String message;
}

class DraftAttemptClaim {
  const DraftAttemptClaim({required this.previous, required this.started});

  final PendingSyncItem previous;
  final PendingSyncItem started;
}

enum DraftDeleteOutcome { deleted, needsConfirmation }

enum DraftStoreFailure {
  keyStorage,
  keyMissing,
  encryptionUnavailable,
  wrongKeyOrCorrupt,
  scopeMismatch,
  openFailed,
}

class DraftStoreException implements Exception {
  const DraftStoreException(this.failure);

  final DraftStoreFailure failure;

  @override
  String toString() => 'DraftStoreException(${failure.name})';
}

class DraftNotFoundException implements Exception {
  const DraftNotFoundException();

  @override
  String toString() => 'DraftNotFoundException';
}

class DraftEntryConflict implements Exception {
  const DraftEntryConflict(this.existingDraftId);

  final String existingDraftId;

  @override
  String toString() => 'DraftEntryConflict';
}

class DraftAttemptNotAllowedException implements Exception {
  const DraftAttemptNotAllowedException();

  @override
  String toString() => 'DraftAttemptNotAllowedException';
}

class DraftSubmitInProgressException implements Exception {
  const DraftSubmitInProgressException();

  @override
  String toString() => 'DraftSubmitInProgressException';
}

class DraftNeedsReviewException implements Exception {
  const DraftNeedsReviewException();

  @override
  String toString() => 'DraftNeedsReviewException';
}
