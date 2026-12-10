import 'package:drift/drift.dart';

part 'draft_database.g.dart';

enum DraftSyncOperation { create, update }

enum DraftSyncStatus {
  queued,
  sending,
  waiting,
  uncertain,
  conflict,
  blocked,
  needsReview,
}

class DraftAccountStates extends Table {
  IntColumn get id => integer()();
  TextColumn get accountId => text()();
  TextColumn get apiOrigin => text()();
  TextColumn get lastPersonalNotebookId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'drafts_account_updated', columns: {#accountId, #updatedAt})
class Drafts extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get notebookId => text()();
  TextColumn get recordDate => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get entryId => text().nullable()();
  IntColumn get baseVersion => integer().nullable()();
  IntColumn get localRevision => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>>? get uniqueKeys => [
    {entryId},
  ];
}

@TableIndex(
  name: 'pending_sync_items_draft_position',
  columns: {#draftId, #position},
)
@TableIndex(name: 'pending_sync_items_status', columns: {#status})
class PendingSyncItems extends Table {
  TextColumn get id => text()();
  TextColumn get draftId => text()();
  IntColumn get draftRevision => integer()();
  TextColumn get operation => textEnum<DraftSyncOperation>()();
  TextColumn get notebookId => text()();
  TextColumn get entryId => text().nullable()();
  IntColumn get baseVersion => integer().nullable()();
  TextColumn get recordDate => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get idempotencyKey => text()();
  TextColumn get requestSnapshot => text()();
  TextColumn get status => textEnum<DraftSyncStatus>()();
  IntColumn get position => integer()();
  DateTimeColumn get firstAttemptAt => dateTime().nullable()();
  DateTimeColumn get lastAttemptAt => dateTime().nullable()();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  TextColumn get lastErrorCode => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [DraftAccountStates, Drafts, PendingSyncItems])
class DraftDatabase extends _$DraftDatabase {
  DraftDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
  );
}
