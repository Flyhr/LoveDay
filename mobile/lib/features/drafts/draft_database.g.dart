// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'draft_database.dart';

// ignore_for_file: type=lint
class $DraftAccountStatesTable extends DraftAccountStates
    with TableInfo<$DraftAccountStatesTable, DraftAccountState> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DraftAccountStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _apiOriginMeta = const VerificationMeta(
    'apiOrigin',
  );
  @override
  late final GeneratedColumn<String> apiOrigin = GeneratedColumn<String>(
    'api_origin',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastPersonalNotebookIdMeta =
      const VerificationMeta('lastPersonalNotebookId');
  @override
  late final GeneratedColumn<String> lastPersonalNotebookId =
      GeneratedColumn<String>(
        'last_personal_notebook_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    apiOrigin,
    lastPersonalNotebookId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'draft_account_states';
  @override
  VerificationContext validateIntegrity(
    Insertable<DraftAccountState> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('api_origin')) {
      context.handle(
        _apiOriginMeta,
        apiOrigin.isAcceptableOrUnknown(data['api_origin']!, _apiOriginMeta),
      );
    } else if (isInserting) {
      context.missing(_apiOriginMeta);
    }
    if (data.containsKey('last_personal_notebook_id')) {
      context.handle(
        _lastPersonalNotebookIdMeta,
        lastPersonalNotebookId.isAcceptableOrUnknown(
          data['last_personal_notebook_id']!,
          _lastPersonalNotebookIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DraftAccountState map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DraftAccountState(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      apiOrigin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}api_origin'],
      )!,
      lastPersonalNotebookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_personal_notebook_id'],
      ),
    );
  }

  @override
  $DraftAccountStatesTable createAlias(String alias) {
    return $DraftAccountStatesTable(attachedDatabase, alias);
  }
}

class DraftAccountState extends DataClass
    implements Insertable<DraftAccountState> {
  final int id;
  final String accountId;
  final String apiOrigin;
  final String? lastPersonalNotebookId;
  const DraftAccountState({
    required this.id,
    required this.accountId,
    required this.apiOrigin,
    this.lastPersonalNotebookId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['account_id'] = Variable<String>(accountId);
    map['api_origin'] = Variable<String>(apiOrigin);
    if (!nullToAbsent || lastPersonalNotebookId != null) {
      map['last_personal_notebook_id'] = Variable<String>(
        lastPersonalNotebookId,
      );
    }
    return map;
  }

  DraftAccountStatesCompanion toCompanion(bool nullToAbsent) {
    return DraftAccountStatesCompanion(
      id: Value(id),
      accountId: Value(accountId),
      apiOrigin: Value(apiOrigin),
      lastPersonalNotebookId: lastPersonalNotebookId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPersonalNotebookId),
    );
  }

  factory DraftAccountState.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DraftAccountState(
      id: serializer.fromJson<int>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      apiOrigin: serializer.fromJson<String>(json['apiOrigin']),
      lastPersonalNotebookId: serializer.fromJson<String?>(
        json['lastPersonalNotebookId'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'accountId': serializer.toJson<String>(accountId),
      'apiOrigin': serializer.toJson<String>(apiOrigin),
      'lastPersonalNotebookId': serializer.toJson<String?>(
        lastPersonalNotebookId,
      ),
    };
  }

  DraftAccountState copyWith({
    int? id,
    String? accountId,
    String? apiOrigin,
    Value<String?> lastPersonalNotebookId = const Value.absent(),
  }) => DraftAccountState(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    apiOrigin: apiOrigin ?? this.apiOrigin,
    lastPersonalNotebookId: lastPersonalNotebookId.present
        ? lastPersonalNotebookId.value
        : this.lastPersonalNotebookId,
  );
  DraftAccountState copyWithCompanion(DraftAccountStatesCompanion data) {
    return DraftAccountState(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      apiOrigin: data.apiOrigin.present ? data.apiOrigin.value : this.apiOrigin,
      lastPersonalNotebookId: data.lastPersonalNotebookId.present
          ? data.lastPersonalNotebookId.value
          : this.lastPersonalNotebookId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DraftAccountState(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('apiOrigin: $apiOrigin, ')
          ..write('lastPersonalNotebookId: $lastPersonalNotebookId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, accountId, apiOrigin, lastPersonalNotebookId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DraftAccountState &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.apiOrigin == this.apiOrigin &&
          other.lastPersonalNotebookId == this.lastPersonalNotebookId);
}

class DraftAccountStatesCompanion extends UpdateCompanion<DraftAccountState> {
  final Value<int> id;
  final Value<String> accountId;
  final Value<String> apiOrigin;
  final Value<String?> lastPersonalNotebookId;
  const DraftAccountStatesCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.apiOrigin = const Value.absent(),
    this.lastPersonalNotebookId = const Value.absent(),
  });
  DraftAccountStatesCompanion.insert({
    this.id = const Value.absent(),
    required String accountId,
    required String apiOrigin,
    this.lastPersonalNotebookId = const Value.absent(),
  }) : accountId = Value(accountId),
       apiOrigin = Value(apiOrigin);
  static Insertable<DraftAccountState> custom({
    Expression<int>? id,
    Expression<String>? accountId,
    Expression<String>? apiOrigin,
    Expression<String>? lastPersonalNotebookId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (apiOrigin != null) 'api_origin': apiOrigin,
      if (lastPersonalNotebookId != null)
        'last_personal_notebook_id': lastPersonalNotebookId,
    });
  }

  DraftAccountStatesCompanion copyWith({
    Value<int>? id,
    Value<String>? accountId,
    Value<String>? apiOrigin,
    Value<String?>? lastPersonalNotebookId,
  }) {
    return DraftAccountStatesCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      apiOrigin: apiOrigin ?? this.apiOrigin,
      lastPersonalNotebookId:
          lastPersonalNotebookId ?? this.lastPersonalNotebookId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (apiOrigin.present) {
      map['api_origin'] = Variable<String>(apiOrigin.value);
    }
    if (lastPersonalNotebookId.present) {
      map['last_personal_notebook_id'] = Variable<String>(
        lastPersonalNotebookId.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DraftAccountStatesCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('apiOrigin: $apiOrigin, ')
          ..write('lastPersonalNotebookId: $lastPersonalNotebookId')
          ..write(')'))
        .toString();
  }
}

class $DraftsTable extends Drafts with TableInfo<$DraftsTable, Draft> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notebookIdMeta = const VerificationMeta(
    'notebookId',
  );
  @override
  late final GeneratedColumn<String> notebookId = GeneratedColumn<String>(
    'notebook_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordDateMeta = const VerificationMeta(
    'recordDate',
  );
  @override
  late final GeneratedColumn<String> recordDate = GeneratedColumn<String>(
    'record_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _baseVersionMeta = const VerificationMeta(
    'baseVersion',
  );
  @override
  late final GeneratedColumn<int> baseVersion = GeneratedColumn<int>(
    'base_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _localRevisionMeta = const VerificationMeta(
    'localRevision',
  );
  @override
  late final GeneratedColumn<int> localRevision = GeneratedColumn<int>(
    'local_revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    notebookId,
    recordDate,
    title,
    body,
    entryId,
    baseVersion,
    localRevision,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<Draft> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('notebook_id')) {
      context.handle(
        _notebookIdMeta,
        notebookId.isAcceptableOrUnknown(data['notebook_id']!, _notebookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_notebookIdMeta);
    }
    if (data.containsKey('record_date')) {
      context.handle(
        _recordDateMeta,
        recordDate.isAcceptableOrUnknown(data['record_date']!, _recordDateMeta),
      );
    } else if (isInserting) {
      context.missing(_recordDateMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    }
    if (data.containsKey('base_version')) {
      context.handle(
        _baseVersionMeta,
        baseVersion.isAcceptableOrUnknown(
          data['base_version']!,
          _baseVersionMeta,
        ),
      );
    }
    if (data.containsKey('local_revision')) {
      context.handle(
        _localRevisionMeta,
        localRevision.isAcceptableOrUnknown(
          data['local_revision']!,
          _localRevisionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_localRevisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {entryId},
  ];
  @override
  Draft map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Draft(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      notebookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notebook_id'],
      )!,
      recordDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_date'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      ),
      baseVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}base_version'],
      ),
      localRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $DraftsTable createAlias(String alias) {
    return $DraftsTable(attachedDatabase, alias);
  }
}

class Draft extends DataClass implements Insertable<Draft> {
  final String id;
  final String accountId;
  final String notebookId;
  final String recordDate;
  final String title;
  final String body;
  final String? entryId;
  final int? baseVersion;
  final int localRevision;
  final DateTime createdAt;
  final DateTime updatedAt;
  const Draft({
    required this.id,
    required this.accountId,
    required this.notebookId,
    required this.recordDate,
    required this.title,
    required this.body,
    this.entryId,
    this.baseVersion,
    required this.localRevision,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['notebook_id'] = Variable<String>(notebookId);
    map['record_date'] = Variable<String>(recordDate);
    map['title'] = Variable<String>(title);
    map['body'] = Variable<String>(body);
    if (!nullToAbsent || entryId != null) {
      map['entry_id'] = Variable<String>(entryId);
    }
    if (!nullToAbsent || baseVersion != null) {
      map['base_version'] = Variable<int>(baseVersion);
    }
    map['local_revision'] = Variable<int>(localRevision);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  DraftsCompanion toCompanion(bool nullToAbsent) {
    return DraftsCompanion(
      id: Value(id),
      accountId: Value(accountId),
      notebookId: Value(notebookId),
      recordDate: Value(recordDate),
      title: Value(title),
      body: Value(body),
      entryId: entryId == null && nullToAbsent
          ? const Value.absent()
          : Value(entryId),
      baseVersion: baseVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(baseVersion),
      localRevision: Value(localRevision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Draft.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Draft(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      notebookId: serializer.fromJson<String>(json['notebookId']),
      recordDate: serializer.fromJson<String>(json['recordDate']),
      title: serializer.fromJson<String>(json['title']),
      body: serializer.fromJson<String>(json['body']),
      entryId: serializer.fromJson<String?>(json['entryId']),
      baseVersion: serializer.fromJson<int?>(json['baseVersion']),
      localRevision: serializer.fromJson<int>(json['localRevision']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'notebookId': serializer.toJson<String>(notebookId),
      'recordDate': serializer.toJson<String>(recordDate),
      'title': serializer.toJson<String>(title),
      'body': serializer.toJson<String>(body),
      'entryId': serializer.toJson<String?>(entryId),
      'baseVersion': serializer.toJson<int?>(baseVersion),
      'localRevision': serializer.toJson<int>(localRevision),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  Draft copyWith({
    String? id,
    String? accountId,
    String? notebookId,
    String? recordDate,
    String? title,
    String? body,
    Value<String?> entryId = const Value.absent(),
    Value<int?> baseVersion = const Value.absent(),
    int? localRevision,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Draft(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    notebookId: notebookId ?? this.notebookId,
    recordDate: recordDate ?? this.recordDate,
    title: title ?? this.title,
    body: body ?? this.body,
    entryId: entryId.present ? entryId.value : this.entryId,
    baseVersion: baseVersion.present ? baseVersion.value : this.baseVersion,
    localRevision: localRevision ?? this.localRevision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Draft copyWithCompanion(DraftsCompanion data) {
    return Draft(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      notebookId: data.notebookId.present
          ? data.notebookId.value
          : this.notebookId,
      recordDate: data.recordDate.present
          ? data.recordDate.value
          : this.recordDate,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      baseVersion: data.baseVersion.present
          ? data.baseVersion.value
          : this.baseVersion,
      localRevision: data.localRevision.present
          ? data.localRevision.value
          : this.localRevision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Draft(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('notebookId: $notebookId, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('entryId: $entryId, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('localRevision: $localRevision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    notebookId,
    recordDate,
    title,
    body,
    entryId,
    baseVersion,
    localRevision,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Draft &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.notebookId == this.notebookId &&
          other.recordDate == this.recordDate &&
          other.title == this.title &&
          other.body == this.body &&
          other.entryId == this.entryId &&
          other.baseVersion == this.baseVersion &&
          other.localRevision == this.localRevision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class DraftsCompanion extends UpdateCompanion<Draft> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> notebookId;
  final Value<String> recordDate;
  final Value<String> title;
  final Value<String> body;
  final Value<String?> entryId;
  final Value<int?> baseVersion;
  final Value<int> localRevision;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const DraftsCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.notebookId = const Value.absent(),
    this.recordDate = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.entryId = const Value.absent(),
    this.baseVersion = const Value.absent(),
    this.localRevision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DraftsCompanion.insert({
    required String id,
    required String accountId,
    required String notebookId,
    required String recordDate,
    required String title,
    required String body,
    this.entryId = const Value.absent(),
    this.baseVersion = const Value.absent(),
    required int localRevision,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       notebookId = Value(notebookId),
       recordDate = Value(recordDate),
       title = Value(title),
       body = Value(body),
       localRevision = Value(localRevision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<Draft> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? notebookId,
    Expression<String>? recordDate,
    Expression<String>? title,
    Expression<String>? body,
    Expression<String>? entryId,
    Expression<int>? baseVersion,
    Expression<int>? localRevision,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (notebookId != null) 'notebook_id': notebookId,
      if (recordDate != null) 'record_date': recordDate,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (entryId != null) 'entry_id': entryId,
      if (baseVersion != null) 'base_version': baseVersion,
      if (localRevision != null) 'local_revision': localRevision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DraftsCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? notebookId,
    Value<String>? recordDate,
    Value<String>? title,
    Value<String>? body,
    Value<String?>? entryId,
    Value<int?>? baseVersion,
    Value<int>? localRevision,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return DraftsCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      notebookId: notebookId ?? this.notebookId,
      recordDate: recordDate ?? this.recordDate,
      title: title ?? this.title,
      body: body ?? this.body,
      entryId: entryId ?? this.entryId,
      baseVersion: baseVersion ?? this.baseVersion,
      localRevision: localRevision ?? this.localRevision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (notebookId.present) {
      map['notebook_id'] = Variable<String>(notebookId.value);
    }
    if (recordDate.present) {
      map['record_date'] = Variable<String>(recordDate.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (baseVersion.present) {
      map['base_version'] = Variable<int>(baseVersion.value);
    }
    if (localRevision.present) {
      map['local_revision'] = Variable<int>(localRevision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DraftsCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('notebookId: $notebookId, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('entryId: $entryId, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('localRevision: $localRevision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingSyncItemsTable extends PendingSyncItems
    with TableInfo<$PendingSyncItemsTable, PendingSyncItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingSyncItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftIdMeta = const VerificationMeta(
    'draftId',
  );
  @override
  late final GeneratedColumn<String> draftId = GeneratedColumn<String>(
    'draft_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftRevisionMeta = const VerificationMeta(
    'draftRevision',
  );
  @override
  late final GeneratedColumn<int> draftRevision = GeneratedColumn<int>(
    'draft_revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DraftSyncOperation, String>
  operation =
      GeneratedColumn<String>(
        'operation',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DraftSyncOperation>(
        $PendingSyncItemsTable.$converteroperation,
      );
  static const VerificationMeta _notebookIdMeta = const VerificationMeta(
    'notebookId',
  );
  @override
  late final GeneratedColumn<String> notebookId = GeneratedColumn<String>(
    'notebook_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _baseVersionMeta = const VerificationMeta(
    'baseVersion',
  );
  @override
  late final GeneratedColumn<int> baseVersion = GeneratedColumn<int>(
    'base_version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _recordDateMeta = const VerificationMeta(
    'recordDate',
  );
  @override
  late final GeneratedColumn<String> recordDate = GeneratedColumn<String>(
    'record_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idempotencyKeyMeta = const VerificationMeta(
    'idempotencyKey',
  );
  @override
  late final GeneratedColumn<String> idempotencyKey = GeneratedColumn<String>(
    'idempotency_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestSnapshotMeta = const VerificationMeta(
    'requestSnapshot',
  );
  @override
  late final GeneratedColumn<String> requestSnapshot = GeneratedColumn<String>(
    'request_snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DraftSyncStatus, String> status =
      GeneratedColumn<String>(
        'status',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DraftSyncStatus>($PendingSyncItemsTable.$converterstatus);
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _firstAttemptAtMeta = const VerificationMeta(
    'firstAttemptAt',
  );
  @override
  late final GeneratedColumn<DateTime> firstAttemptAt =
      GeneratedColumn<DateTime>(
        'first_attempt_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastAttemptAtMeta = const VerificationMeta(
    'lastAttemptAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastAttemptAt =
      GeneratedColumn<DateTime>(
        'last_attempt_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _nextAttemptAtMeta = const VerificationMeta(
    'nextAttemptAt',
  );
  @override
  late final GeneratedColumn<DateTime> nextAttemptAt =
      GeneratedColumn<DateTime>(
        'next_attempt_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _lastErrorCodeMeta = const VerificationMeta(
    'lastErrorCode',
  );
  @override
  late final GeneratedColumn<String> lastErrorCode = GeneratedColumn<String>(
    'last_error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    draftId,
    draftRevision,
    operation,
    notebookId,
    entryId,
    baseVersion,
    recordDate,
    title,
    body,
    idempotencyKey,
    requestSnapshot,
    status,
    position,
    firstAttemptAt,
    lastAttemptAt,
    nextAttemptAt,
    lastErrorCode,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_sync_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingSyncItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('draft_id')) {
      context.handle(
        _draftIdMeta,
        draftId.isAcceptableOrUnknown(data['draft_id']!, _draftIdMeta),
      );
    } else if (isInserting) {
      context.missing(_draftIdMeta);
    }
    if (data.containsKey('draft_revision')) {
      context.handle(
        _draftRevisionMeta,
        draftRevision.isAcceptableOrUnknown(
          data['draft_revision']!,
          _draftRevisionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_draftRevisionMeta);
    }
    if (data.containsKey('notebook_id')) {
      context.handle(
        _notebookIdMeta,
        notebookId.isAcceptableOrUnknown(data['notebook_id']!, _notebookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_notebookIdMeta);
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    }
    if (data.containsKey('base_version')) {
      context.handle(
        _baseVersionMeta,
        baseVersion.isAcceptableOrUnknown(
          data['base_version']!,
          _baseVersionMeta,
        ),
      );
    }
    if (data.containsKey('record_date')) {
      context.handle(
        _recordDateMeta,
        recordDate.isAcceptableOrUnknown(data['record_date']!, _recordDateMeta),
      );
    } else if (isInserting) {
      context.missing(_recordDateMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('idempotency_key')) {
      context.handle(
        _idempotencyKeyMeta,
        idempotencyKey.isAcceptableOrUnknown(
          data['idempotency_key']!,
          _idempotencyKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_idempotencyKeyMeta);
    }
    if (data.containsKey('request_snapshot')) {
      context.handle(
        _requestSnapshotMeta,
        requestSnapshot.isAcceptableOrUnknown(
          data['request_snapshot']!,
          _requestSnapshotMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_requestSnapshotMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('first_attempt_at')) {
      context.handle(
        _firstAttemptAtMeta,
        firstAttemptAt.isAcceptableOrUnknown(
          data['first_attempt_at']!,
          _firstAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('last_attempt_at')) {
      context.handle(
        _lastAttemptAtMeta,
        lastAttemptAt.isAcceptableOrUnknown(
          data['last_attempt_at']!,
          _lastAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('next_attempt_at')) {
      context.handle(
        _nextAttemptAtMeta,
        nextAttemptAt.isAcceptableOrUnknown(
          data['next_attempt_at']!,
          _nextAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('last_error_code')) {
      context.handle(
        _lastErrorCodeMeta,
        lastErrorCode.isAcceptableOrUnknown(
          data['last_error_code']!,
          _lastErrorCodeMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PendingSyncItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingSyncItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      draftId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}draft_id'],
      )!,
      draftRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}draft_revision'],
      )!,
      operation: $PendingSyncItemsTable.$converteroperation.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}operation'],
        )!,
      ),
      notebookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notebook_id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      ),
      baseVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}base_version'],
      ),
      recordDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_date'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      idempotencyKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}idempotency_key'],
      )!,
      requestSnapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_snapshot'],
      )!,
      status: $PendingSyncItemsTable.$converterstatus.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}status'],
        )!,
      ),
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      firstAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}first_attempt_at'],
      ),
      lastAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_attempt_at'],
      ),
      nextAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}next_attempt_at'],
      ),
      lastErrorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error_code'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PendingSyncItemsTable createAlias(String alias) {
    return $PendingSyncItemsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<DraftSyncOperation, String, String>
  $converteroperation = const EnumNameConverter<DraftSyncOperation>(
    DraftSyncOperation.values,
  );
  static JsonTypeConverter2<DraftSyncStatus, String, String> $converterstatus =
      const EnumNameConverter<DraftSyncStatus>(DraftSyncStatus.values);
}

class PendingSyncItem extends DataClass implements Insertable<PendingSyncItem> {
  final String id;
  final String draftId;
  final int draftRevision;
  final DraftSyncOperation operation;
  final String notebookId;
  final String? entryId;
  final int? baseVersion;
  final String recordDate;
  final String title;
  final String body;
  final String idempotencyKey;
  final String requestSnapshot;
  final DraftSyncStatus status;
  final int position;
  final DateTime? firstAttemptAt;
  final DateTime? lastAttemptAt;
  final DateTime? nextAttemptAt;
  final String? lastErrorCode;
  final DateTime createdAt;
  final DateTime updatedAt;
  const PendingSyncItem({
    required this.id,
    required this.draftId,
    required this.draftRevision,
    required this.operation,
    required this.notebookId,
    this.entryId,
    this.baseVersion,
    required this.recordDate,
    required this.title,
    required this.body,
    required this.idempotencyKey,
    required this.requestSnapshot,
    required this.status,
    required this.position,
    this.firstAttemptAt,
    this.lastAttemptAt,
    this.nextAttemptAt,
    this.lastErrorCode,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['draft_id'] = Variable<String>(draftId);
    map['draft_revision'] = Variable<int>(draftRevision);
    {
      map['operation'] = Variable<String>(
        $PendingSyncItemsTable.$converteroperation.toSql(operation),
      );
    }
    map['notebook_id'] = Variable<String>(notebookId);
    if (!nullToAbsent || entryId != null) {
      map['entry_id'] = Variable<String>(entryId);
    }
    if (!nullToAbsent || baseVersion != null) {
      map['base_version'] = Variable<int>(baseVersion);
    }
    map['record_date'] = Variable<String>(recordDate);
    map['title'] = Variable<String>(title);
    map['body'] = Variable<String>(body);
    map['idempotency_key'] = Variable<String>(idempotencyKey);
    map['request_snapshot'] = Variable<String>(requestSnapshot);
    {
      map['status'] = Variable<String>(
        $PendingSyncItemsTable.$converterstatus.toSql(status),
      );
    }
    map['position'] = Variable<int>(position);
    if (!nullToAbsent || firstAttemptAt != null) {
      map['first_attempt_at'] = Variable<DateTime>(firstAttemptAt);
    }
    if (!nullToAbsent || lastAttemptAt != null) {
      map['last_attempt_at'] = Variable<DateTime>(lastAttemptAt);
    }
    if (!nullToAbsent || nextAttemptAt != null) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt);
    }
    if (!nullToAbsent || lastErrorCode != null) {
      map['last_error_code'] = Variable<String>(lastErrorCode);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  PendingSyncItemsCompanion toCompanion(bool nullToAbsent) {
    return PendingSyncItemsCompanion(
      id: Value(id),
      draftId: Value(draftId),
      draftRevision: Value(draftRevision),
      operation: Value(operation),
      notebookId: Value(notebookId),
      entryId: entryId == null && nullToAbsent
          ? const Value.absent()
          : Value(entryId),
      baseVersion: baseVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(baseVersion),
      recordDate: Value(recordDate),
      title: Value(title),
      body: Value(body),
      idempotencyKey: Value(idempotencyKey),
      requestSnapshot: Value(requestSnapshot),
      status: Value(status),
      position: Value(position),
      firstAttemptAt: firstAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(firstAttemptAt),
      lastAttemptAt: lastAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastAttemptAt),
      nextAttemptAt: nextAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextAttemptAt),
      lastErrorCode: lastErrorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(lastErrorCode),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory PendingSyncItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingSyncItem(
      id: serializer.fromJson<String>(json['id']),
      draftId: serializer.fromJson<String>(json['draftId']),
      draftRevision: serializer.fromJson<int>(json['draftRevision']),
      operation: $PendingSyncItemsTable.$converteroperation.fromJson(
        serializer.fromJson<String>(json['operation']),
      ),
      notebookId: serializer.fromJson<String>(json['notebookId']),
      entryId: serializer.fromJson<String?>(json['entryId']),
      baseVersion: serializer.fromJson<int?>(json['baseVersion']),
      recordDate: serializer.fromJson<String>(json['recordDate']),
      title: serializer.fromJson<String>(json['title']),
      body: serializer.fromJson<String>(json['body']),
      idempotencyKey: serializer.fromJson<String>(json['idempotencyKey']),
      requestSnapshot: serializer.fromJson<String>(json['requestSnapshot']),
      status: $PendingSyncItemsTable.$converterstatus.fromJson(
        serializer.fromJson<String>(json['status']),
      ),
      position: serializer.fromJson<int>(json['position']),
      firstAttemptAt: serializer.fromJson<DateTime?>(json['firstAttemptAt']),
      lastAttemptAt: serializer.fromJson<DateTime?>(json['lastAttemptAt']),
      nextAttemptAt: serializer.fromJson<DateTime?>(json['nextAttemptAt']),
      lastErrorCode: serializer.fromJson<String?>(json['lastErrorCode']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'draftId': serializer.toJson<String>(draftId),
      'draftRevision': serializer.toJson<int>(draftRevision),
      'operation': serializer.toJson<String>(
        $PendingSyncItemsTable.$converteroperation.toJson(operation),
      ),
      'notebookId': serializer.toJson<String>(notebookId),
      'entryId': serializer.toJson<String?>(entryId),
      'baseVersion': serializer.toJson<int?>(baseVersion),
      'recordDate': serializer.toJson<String>(recordDate),
      'title': serializer.toJson<String>(title),
      'body': serializer.toJson<String>(body),
      'idempotencyKey': serializer.toJson<String>(idempotencyKey),
      'requestSnapshot': serializer.toJson<String>(requestSnapshot),
      'status': serializer.toJson<String>(
        $PendingSyncItemsTable.$converterstatus.toJson(status),
      ),
      'position': serializer.toJson<int>(position),
      'firstAttemptAt': serializer.toJson<DateTime?>(firstAttemptAt),
      'lastAttemptAt': serializer.toJson<DateTime?>(lastAttemptAt),
      'nextAttemptAt': serializer.toJson<DateTime?>(nextAttemptAt),
      'lastErrorCode': serializer.toJson<String?>(lastErrorCode),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  PendingSyncItem copyWith({
    String? id,
    String? draftId,
    int? draftRevision,
    DraftSyncOperation? operation,
    String? notebookId,
    Value<String?> entryId = const Value.absent(),
    Value<int?> baseVersion = const Value.absent(),
    String? recordDate,
    String? title,
    String? body,
    String? idempotencyKey,
    String? requestSnapshot,
    DraftSyncStatus? status,
    int? position,
    Value<DateTime?> firstAttemptAt = const Value.absent(),
    Value<DateTime?> lastAttemptAt = const Value.absent(),
    Value<DateTime?> nextAttemptAt = const Value.absent(),
    Value<String?> lastErrorCode = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => PendingSyncItem(
    id: id ?? this.id,
    draftId: draftId ?? this.draftId,
    draftRevision: draftRevision ?? this.draftRevision,
    operation: operation ?? this.operation,
    notebookId: notebookId ?? this.notebookId,
    entryId: entryId.present ? entryId.value : this.entryId,
    baseVersion: baseVersion.present ? baseVersion.value : this.baseVersion,
    recordDate: recordDate ?? this.recordDate,
    title: title ?? this.title,
    body: body ?? this.body,
    idempotencyKey: idempotencyKey ?? this.idempotencyKey,
    requestSnapshot: requestSnapshot ?? this.requestSnapshot,
    status: status ?? this.status,
    position: position ?? this.position,
    firstAttemptAt: firstAttemptAt.present
        ? firstAttemptAt.value
        : this.firstAttemptAt,
    lastAttemptAt: lastAttemptAt.present
        ? lastAttemptAt.value
        : this.lastAttemptAt,
    nextAttemptAt: nextAttemptAt.present
        ? nextAttemptAt.value
        : this.nextAttemptAt,
    lastErrorCode: lastErrorCode.present
        ? lastErrorCode.value
        : this.lastErrorCode,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PendingSyncItem copyWithCompanion(PendingSyncItemsCompanion data) {
    return PendingSyncItem(
      id: data.id.present ? data.id.value : this.id,
      draftId: data.draftId.present ? data.draftId.value : this.draftId,
      draftRevision: data.draftRevision.present
          ? data.draftRevision.value
          : this.draftRevision,
      operation: data.operation.present ? data.operation.value : this.operation,
      notebookId: data.notebookId.present
          ? data.notebookId.value
          : this.notebookId,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      baseVersion: data.baseVersion.present
          ? data.baseVersion.value
          : this.baseVersion,
      recordDate: data.recordDate.present
          ? data.recordDate.value
          : this.recordDate,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      idempotencyKey: data.idempotencyKey.present
          ? data.idempotencyKey.value
          : this.idempotencyKey,
      requestSnapshot: data.requestSnapshot.present
          ? data.requestSnapshot.value
          : this.requestSnapshot,
      status: data.status.present ? data.status.value : this.status,
      position: data.position.present ? data.position.value : this.position,
      firstAttemptAt: data.firstAttemptAt.present
          ? data.firstAttemptAt.value
          : this.firstAttemptAt,
      lastAttemptAt: data.lastAttemptAt.present
          ? data.lastAttemptAt.value
          : this.lastAttemptAt,
      nextAttemptAt: data.nextAttemptAt.present
          ? data.nextAttemptAt.value
          : this.nextAttemptAt,
      lastErrorCode: data.lastErrorCode.present
          ? data.lastErrorCode.value
          : this.lastErrorCode,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingSyncItem(')
          ..write('id: $id, ')
          ..write('draftId: $draftId, ')
          ..write('draftRevision: $draftRevision, ')
          ..write('operation: $operation, ')
          ..write('notebookId: $notebookId, ')
          ..write('entryId: $entryId, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('requestSnapshot: $requestSnapshot, ')
          ..write('status: $status, ')
          ..write('position: $position, ')
          ..write('firstAttemptAt: $firstAttemptAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastErrorCode: $lastErrorCode, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    draftId,
    draftRevision,
    operation,
    notebookId,
    entryId,
    baseVersion,
    recordDate,
    title,
    body,
    idempotencyKey,
    requestSnapshot,
    status,
    position,
    firstAttemptAt,
    lastAttemptAt,
    nextAttemptAt,
    lastErrorCode,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingSyncItem &&
          other.id == this.id &&
          other.draftId == this.draftId &&
          other.draftRevision == this.draftRevision &&
          other.operation == this.operation &&
          other.notebookId == this.notebookId &&
          other.entryId == this.entryId &&
          other.baseVersion == this.baseVersion &&
          other.recordDate == this.recordDate &&
          other.title == this.title &&
          other.body == this.body &&
          other.idempotencyKey == this.idempotencyKey &&
          other.requestSnapshot == this.requestSnapshot &&
          other.status == this.status &&
          other.position == this.position &&
          other.firstAttemptAt == this.firstAttemptAt &&
          other.lastAttemptAt == this.lastAttemptAt &&
          other.nextAttemptAt == this.nextAttemptAt &&
          other.lastErrorCode == this.lastErrorCode &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class PendingSyncItemsCompanion extends UpdateCompanion<PendingSyncItem> {
  final Value<String> id;
  final Value<String> draftId;
  final Value<int> draftRevision;
  final Value<DraftSyncOperation> operation;
  final Value<String> notebookId;
  final Value<String?> entryId;
  final Value<int?> baseVersion;
  final Value<String> recordDate;
  final Value<String> title;
  final Value<String> body;
  final Value<String> idempotencyKey;
  final Value<String> requestSnapshot;
  final Value<DraftSyncStatus> status;
  final Value<int> position;
  final Value<DateTime?> firstAttemptAt;
  final Value<DateTime?> lastAttemptAt;
  final Value<DateTime?> nextAttemptAt;
  final Value<String?> lastErrorCode;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const PendingSyncItemsCompanion({
    this.id = const Value.absent(),
    this.draftId = const Value.absent(),
    this.draftRevision = const Value.absent(),
    this.operation = const Value.absent(),
    this.notebookId = const Value.absent(),
    this.entryId = const Value.absent(),
    this.baseVersion = const Value.absent(),
    this.recordDate = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.idempotencyKey = const Value.absent(),
    this.requestSnapshot = const Value.absent(),
    this.status = const Value.absent(),
    this.position = const Value.absent(),
    this.firstAttemptAt = const Value.absent(),
    this.lastAttemptAt = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastErrorCode = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingSyncItemsCompanion.insert({
    required String id,
    required String draftId,
    required int draftRevision,
    required DraftSyncOperation operation,
    required String notebookId,
    this.entryId = const Value.absent(),
    this.baseVersion = const Value.absent(),
    required String recordDate,
    required String title,
    required String body,
    required String idempotencyKey,
    required String requestSnapshot,
    required DraftSyncStatus status,
    required int position,
    this.firstAttemptAt = const Value.absent(),
    this.lastAttemptAt = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastErrorCode = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       draftId = Value(draftId),
       draftRevision = Value(draftRevision),
       operation = Value(operation),
       notebookId = Value(notebookId),
       recordDate = Value(recordDate),
       title = Value(title),
       body = Value(body),
       idempotencyKey = Value(idempotencyKey),
       requestSnapshot = Value(requestSnapshot),
       status = Value(status),
       position = Value(position),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PendingSyncItem> custom({
    Expression<String>? id,
    Expression<String>? draftId,
    Expression<int>? draftRevision,
    Expression<String>? operation,
    Expression<String>? notebookId,
    Expression<String>? entryId,
    Expression<int>? baseVersion,
    Expression<String>? recordDate,
    Expression<String>? title,
    Expression<String>? body,
    Expression<String>? idempotencyKey,
    Expression<String>? requestSnapshot,
    Expression<String>? status,
    Expression<int>? position,
    Expression<DateTime>? firstAttemptAt,
    Expression<DateTime>? lastAttemptAt,
    Expression<DateTime>? nextAttemptAt,
    Expression<String>? lastErrorCode,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (draftId != null) 'draft_id': draftId,
      if (draftRevision != null) 'draft_revision': draftRevision,
      if (operation != null) 'operation': operation,
      if (notebookId != null) 'notebook_id': notebookId,
      if (entryId != null) 'entry_id': entryId,
      if (baseVersion != null) 'base_version': baseVersion,
      if (recordDate != null) 'record_date': recordDate,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      if (requestSnapshot != null) 'request_snapshot': requestSnapshot,
      if (status != null) 'status': status,
      if (position != null) 'position': position,
      if (firstAttemptAt != null) 'first_attempt_at': firstAttemptAt,
      if (lastAttemptAt != null) 'last_attempt_at': lastAttemptAt,
      if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt,
      if (lastErrorCode != null) 'last_error_code': lastErrorCode,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingSyncItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? draftId,
    Value<int>? draftRevision,
    Value<DraftSyncOperation>? operation,
    Value<String>? notebookId,
    Value<String?>? entryId,
    Value<int?>? baseVersion,
    Value<String>? recordDate,
    Value<String>? title,
    Value<String>? body,
    Value<String>? idempotencyKey,
    Value<String>? requestSnapshot,
    Value<DraftSyncStatus>? status,
    Value<int>? position,
    Value<DateTime?>? firstAttemptAt,
    Value<DateTime?>? lastAttemptAt,
    Value<DateTime?>? nextAttemptAt,
    Value<String?>? lastErrorCode,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return PendingSyncItemsCompanion(
      id: id ?? this.id,
      draftId: draftId ?? this.draftId,
      draftRevision: draftRevision ?? this.draftRevision,
      operation: operation ?? this.operation,
      notebookId: notebookId ?? this.notebookId,
      entryId: entryId ?? this.entryId,
      baseVersion: baseVersion ?? this.baseVersion,
      recordDate: recordDate ?? this.recordDate,
      title: title ?? this.title,
      body: body ?? this.body,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      requestSnapshot: requestSnapshot ?? this.requestSnapshot,
      status: status ?? this.status,
      position: position ?? this.position,
      firstAttemptAt: firstAttemptAt ?? this.firstAttemptAt,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      lastErrorCode: lastErrorCode ?? this.lastErrorCode,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (draftId.present) {
      map['draft_id'] = Variable<String>(draftId.value);
    }
    if (draftRevision.present) {
      map['draft_revision'] = Variable<int>(draftRevision.value);
    }
    if (operation.present) {
      map['operation'] = Variable<String>(
        $PendingSyncItemsTable.$converteroperation.toSql(operation.value),
      );
    }
    if (notebookId.present) {
      map['notebook_id'] = Variable<String>(notebookId.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (baseVersion.present) {
      map['base_version'] = Variable<int>(baseVersion.value);
    }
    if (recordDate.present) {
      map['record_date'] = Variable<String>(recordDate.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (idempotencyKey.present) {
      map['idempotency_key'] = Variable<String>(idempotencyKey.value);
    }
    if (requestSnapshot.present) {
      map['request_snapshot'] = Variable<String>(requestSnapshot.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(
        $PendingSyncItemsTable.$converterstatus.toSql(status.value),
      );
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (firstAttemptAt.present) {
      map['first_attempt_at'] = Variable<DateTime>(firstAttemptAt.value);
    }
    if (lastAttemptAt.present) {
      map['last_attempt_at'] = Variable<DateTime>(lastAttemptAt.value);
    }
    if (nextAttemptAt.present) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt.value);
    }
    if (lastErrorCode.present) {
      map['last_error_code'] = Variable<String>(lastErrorCode.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingSyncItemsCompanion(')
          ..write('id: $id, ')
          ..write('draftId: $draftId, ')
          ..write('draftRevision: $draftRevision, ')
          ..write('operation: $operation, ')
          ..write('notebookId: $notebookId, ')
          ..write('entryId: $entryId, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('requestSnapshot: $requestSnapshot, ')
          ..write('status: $status, ')
          ..write('position: $position, ')
          ..write('firstAttemptAt: $firstAttemptAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastErrorCode: $lastErrorCode, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CachedEntriesTable extends CachedEntries
    with TableInfo<$CachedEntriesTable, CachedEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CachedEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notebookIdMeta = const VerificationMeta(
    'notebookId',
  );
  @override
  late final GeneratedColumn<String> notebookId = GeneratedColumn<String>(
    'notebook_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recordDateMeta = const VerificationMeta(
    'recordDate',
  );
  @override
  late final GeneratedColumn<String> recordDate = GeneratedColumn<String>(
    'record_date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isAuthorMeta = const VerificationMeta(
    'isAuthor',
  );
  @override
  late final GeneratedColumn<bool> isAuthor = GeneratedColumn<bool>(
    'is_author',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_author" IN (0, 1))',
    ),
  );
  static const VerificationMeta _scanIdMeta = const VerificationMeta('scanId');
  @override
  late final GeneratedColumn<int> scanId = GeneratedColumn<int>(
    'scan_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    notebookId,
    recordDate,
    title,
    body,
    version,
    createdAt,
    updatedAt,
    isAuthor,
    scanId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cached_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<CachedEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('notebook_id')) {
      context.handle(
        _notebookIdMeta,
        notebookId.isAcceptableOrUnknown(data['notebook_id']!, _notebookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_notebookIdMeta);
    }
    if (data.containsKey('record_date')) {
      context.handle(
        _recordDateMeta,
        recordDate.isAcceptableOrUnknown(data['record_date']!, _recordDateMeta),
      );
    } else if (isInserting) {
      context.missing(_recordDateMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('is_author')) {
      context.handle(
        _isAuthorMeta,
        isAuthor.isAcceptableOrUnknown(data['is_author']!, _isAuthorMeta),
      );
    } else if (isInserting) {
      context.missing(_isAuthorMeta);
    }
    if (data.containsKey('scan_id')) {
      context.handle(
        _scanIdMeta,
        scanId.isAcceptableOrUnknown(data['scan_id']!, _scanIdMeta),
      );
    } else if (isInserting) {
      context.missing(_scanIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CachedEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CachedEntry(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      notebookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notebook_id'],
      )!,
      recordDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}record_date'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      isAuthor: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_author'],
      )!,
      scanId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scan_id'],
      )!,
    );
  }

  @override
  $CachedEntriesTable createAlias(String alias) {
    return $CachedEntriesTable(attachedDatabase, alias);
  }
}

class CachedEntry extends DataClass implements Insertable<CachedEntry> {
  final String id;
  final String notebookId;
  final String recordDate;
  final String title;
  final String body;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isAuthor;
  final int scanId;
  const CachedEntry({
    required this.id,
    required this.notebookId,
    required this.recordDate,
    required this.title,
    required this.body,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.isAuthor,
    required this.scanId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['notebook_id'] = Variable<String>(notebookId);
    map['record_date'] = Variable<String>(recordDate);
    map['title'] = Variable<String>(title);
    map['body'] = Variable<String>(body);
    map['version'] = Variable<int>(version);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['is_author'] = Variable<bool>(isAuthor);
    map['scan_id'] = Variable<int>(scanId);
    return map;
  }

  CachedEntriesCompanion toCompanion(bool nullToAbsent) {
    return CachedEntriesCompanion(
      id: Value(id),
      notebookId: Value(notebookId),
      recordDate: Value(recordDate),
      title: Value(title),
      body: Value(body),
      version: Value(version),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      isAuthor: Value(isAuthor),
      scanId: Value(scanId),
    );
  }

  factory CachedEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CachedEntry(
      id: serializer.fromJson<String>(json['id']),
      notebookId: serializer.fromJson<String>(json['notebookId']),
      recordDate: serializer.fromJson<String>(json['recordDate']),
      title: serializer.fromJson<String>(json['title']),
      body: serializer.fromJson<String>(json['body']),
      version: serializer.fromJson<int>(json['version']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      isAuthor: serializer.fromJson<bool>(json['isAuthor']),
      scanId: serializer.fromJson<int>(json['scanId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'notebookId': serializer.toJson<String>(notebookId),
      'recordDate': serializer.toJson<String>(recordDate),
      'title': serializer.toJson<String>(title),
      'body': serializer.toJson<String>(body),
      'version': serializer.toJson<int>(version),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'isAuthor': serializer.toJson<bool>(isAuthor),
      'scanId': serializer.toJson<int>(scanId),
    };
  }

  CachedEntry copyWith({
    String? id,
    String? notebookId,
    String? recordDate,
    String? title,
    String? body,
    int? version,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isAuthor,
    int? scanId,
  }) => CachedEntry(
    id: id ?? this.id,
    notebookId: notebookId ?? this.notebookId,
    recordDate: recordDate ?? this.recordDate,
    title: title ?? this.title,
    body: body ?? this.body,
    version: version ?? this.version,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    isAuthor: isAuthor ?? this.isAuthor,
    scanId: scanId ?? this.scanId,
  );
  CachedEntry copyWithCompanion(CachedEntriesCompanion data) {
    return CachedEntry(
      id: data.id.present ? data.id.value : this.id,
      notebookId: data.notebookId.present
          ? data.notebookId.value
          : this.notebookId,
      recordDate: data.recordDate.present
          ? data.recordDate.value
          : this.recordDate,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      version: data.version.present ? data.version.value : this.version,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      isAuthor: data.isAuthor.present ? data.isAuthor.value : this.isAuthor,
      scanId: data.scanId.present ? data.scanId.value : this.scanId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CachedEntry(')
          ..write('id: $id, ')
          ..write('notebookId: $notebookId, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('version: $version, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isAuthor: $isAuthor, ')
          ..write('scanId: $scanId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    notebookId,
    recordDate,
    title,
    body,
    version,
    createdAt,
    updatedAt,
    isAuthor,
    scanId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CachedEntry &&
          other.id == this.id &&
          other.notebookId == this.notebookId &&
          other.recordDate == this.recordDate &&
          other.title == this.title &&
          other.body == this.body &&
          other.version == this.version &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.isAuthor == this.isAuthor &&
          other.scanId == this.scanId);
}

class CachedEntriesCompanion extends UpdateCompanion<CachedEntry> {
  final Value<String> id;
  final Value<String> notebookId;
  final Value<String> recordDate;
  final Value<String> title;
  final Value<String> body;
  final Value<int> version;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<bool> isAuthor;
  final Value<int> scanId;
  final Value<int> rowid;
  const CachedEntriesCompanion({
    this.id = const Value.absent(),
    this.notebookId = const Value.absent(),
    this.recordDate = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.version = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.isAuthor = const Value.absent(),
    this.scanId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CachedEntriesCompanion.insert({
    required String id,
    required String notebookId,
    required String recordDate,
    required String title,
    required String body,
    required int version,
    required DateTime createdAt,
    required DateTime updatedAt,
    required bool isAuthor,
    required int scanId,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       notebookId = Value(notebookId),
       recordDate = Value(recordDate),
       title = Value(title),
       body = Value(body),
       version = Value(version),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       isAuthor = Value(isAuthor),
       scanId = Value(scanId);
  static Insertable<CachedEntry> custom({
    Expression<String>? id,
    Expression<String>? notebookId,
    Expression<String>? recordDate,
    Expression<String>? title,
    Expression<String>? body,
    Expression<int>? version,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<bool>? isAuthor,
    Expression<int>? scanId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (notebookId != null) 'notebook_id': notebookId,
      if (recordDate != null) 'record_date': recordDate,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (version != null) 'version': version,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (isAuthor != null) 'is_author': isAuthor,
      if (scanId != null) 'scan_id': scanId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CachedEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? notebookId,
    Value<String>? recordDate,
    Value<String>? title,
    Value<String>? body,
    Value<int>? version,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<bool>? isAuthor,
    Value<int>? scanId,
    Value<int>? rowid,
  }) {
    return CachedEntriesCompanion(
      id: id ?? this.id,
      notebookId: notebookId ?? this.notebookId,
      recordDate: recordDate ?? this.recordDate,
      title: title ?? this.title,
      body: body ?? this.body,
      version: version ?? this.version,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isAuthor: isAuthor ?? this.isAuthor,
      scanId: scanId ?? this.scanId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (notebookId.present) {
      map['notebook_id'] = Variable<String>(notebookId.value);
    }
    if (recordDate.present) {
      map['record_date'] = Variable<String>(recordDate.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (isAuthor.present) {
      map['is_author'] = Variable<bool>(isAuthor.value);
    }
    if (scanId.present) {
      map['scan_id'] = Variable<int>(scanId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CachedEntriesCompanion(')
          ..write('id: $id, ')
          ..write('notebookId: $notebookId, ')
          ..write('recordDate: $recordDate, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('version: $version, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isAuthor: $isAuthor, ')
          ..write('scanId: $scanId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfflineCacheStatesTable extends OfflineCacheStates
    with TableInfo<$OfflineCacheStatesTable, OfflineCacheState> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfflineCacheStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notebookIdMeta = const VerificationMeta(
    'notebookId',
  );
  @override
  late final GeneratedColumn<String> notebookId = GeneratedColumn<String>(
    'notebook_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scanIdMeta = const VerificationMeta('scanId');
  @override
  late final GeneratedColumn<int> scanId = GeneratedColumn<int>(
    'scan_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<DateTime> completedAt = GeneratedColumn<DateTime>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, notebookId, scanId, completedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'offline_cache_states';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfflineCacheState> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('notebook_id')) {
      context.handle(
        _notebookIdMeta,
        notebookId.isAcceptableOrUnknown(data['notebook_id']!, _notebookIdMeta),
      );
    }
    if (data.containsKey('scan_id')) {
      context.handle(
        _scanIdMeta,
        scanId.isAcceptableOrUnknown(data['scan_id']!, _scanIdMeta),
      );
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OfflineCacheState map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfflineCacheState(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      notebookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notebook_id'],
      ),
      scanId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}scan_id'],
      )!,
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}completed_at'],
      ),
    );
  }

  @override
  $OfflineCacheStatesTable createAlias(String alias) {
    return $OfflineCacheStatesTable(attachedDatabase, alias);
  }
}

class OfflineCacheState extends DataClass
    implements Insertable<OfflineCacheState> {
  final int id;
  final String? notebookId;
  final int scanId;
  final DateTime? completedAt;
  const OfflineCacheState({
    required this.id,
    this.notebookId,
    required this.scanId,
    this.completedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || notebookId != null) {
      map['notebook_id'] = Variable<String>(notebookId);
    }
    map['scan_id'] = Variable<int>(scanId);
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<DateTime>(completedAt);
    }
    return map;
  }

  OfflineCacheStatesCompanion toCompanion(bool nullToAbsent) {
    return OfflineCacheStatesCompanion(
      id: Value(id),
      notebookId: notebookId == null && nullToAbsent
          ? const Value.absent()
          : Value(notebookId),
      scanId: Value(scanId),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
    );
  }

  factory OfflineCacheState.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfflineCacheState(
      id: serializer.fromJson<int>(json['id']),
      notebookId: serializer.fromJson<String?>(json['notebookId']),
      scanId: serializer.fromJson<int>(json['scanId']),
      completedAt: serializer.fromJson<DateTime?>(json['completedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'notebookId': serializer.toJson<String?>(notebookId),
      'scanId': serializer.toJson<int>(scanId),
      'completedAt': serializer.toJson<DateTime?>(completedAt),
    };
  }

  OfflineCacheState copyWith({
    int? id,
    Value<String?> notebookId = const Value.absent(),
    int? scanId,
    Value<DateTime?> completedAt = const Value.absent(),
  }) => OfflineCacheState(
    id: id ?? this.id,
    notebookId: notebookId.present ? notebookId.value : this.notebookId,
    scanId: scanId ?? this.scanId,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
  );
  OfflineCacheState copyWithCompanion(OfflineCacheStatesCompanion data) {
    return OfflineCacheState(
      id: data.id.present ? data.id.value : this.id,
      notebookId: data.notebookId.present
          ? data.notebookId.value
          : this.notebookId,
      scanId: data.scanId.present ? data.scanId.value : this.scanId,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfflineCacheState(')
          ..write('id: $id, ')
          ..write('notebookId: $notebookId, ')
          ..write('scanId: $scanId, ')
          ..write('completedAt: $completedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, notebookId, scanId, completedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfflineCacheState &&
          other.id == this.id &&
          other.notebookId == this.notebookId &&
          other.scanId == this.scanId &&
          other.completedAt == this.completedAt);
}

class OfflineCacheStatesCompanion extends UpdateCompanion<OfflineCacheState> {
  final Value<int> id;
  final Value<String?> notebookId;
  final Value<int> scanId;
  final Value<DateTime?> completedAt;
  const OfflineCacheStatesCompanion({
    this.id = const Value.absent(),
    this.notebookId = const Value.absent(),
    this.scanId = const Value.absent(),
    this.completedAt = const Value.absent(),
  });
  OfflineCacheStatesCompanion.insert({
    this.id = const Value.absent(),
    this.notebookId = const Value.absent(),
    this.scanId = const Value.absent(),
    this.completedAt = const Value.absent(),
  });
  static Insertable<OfflineCacheState> custom({
    Expression<int>? id,
    Expression<String>? notebookId,
    Expression<int>? scanId,
    Expression<DateTime>? completedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (notebookId != null) 'notebook_id': notebookId,
      if (scanId != null) 'scan_id': scanId,
      if (completedAt != null) 'completed_at': completedAt,
    });
  }

  OfflineCacheStatesCompanion copyWith({
    Value<int>? id,
    Value<String?>? notebookId,
    Value<int>? scanId,
    Value<DateTime?>? completedAt,
  }) {
    return OfflineCacheStatesCompanion(
      id: id ?? this.id,
      notebookId: notebookId ?? this.notebookId,
      scanId: scanId ?? this.scanId,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (notebookId.present) {
      map['notebook_id'] = Variable<String>(notebookId.value);
    }
    if (scanId.present) {
      map['scan_id'] = Variable<int>(scanId.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<DateTime>(completedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfflineCacheStatesCompanion(')
          ..write('id: $id, ')
          ..write('notebookId: $notebookId, ')
          ..write('scanId: $scanId, ')
          ..write('completedAt: $completedAt')
          ..write(')'))
        .toString();
  }
}

abstract class _$DraftDatabase extends GeneratedDatabase {
  _$DraftDatabase(QueryExecutor e) : super(e);
  $DraftDatabaseManager get managers => $DraftDatabaseManager(this);
  late final $DraftAccountStatesTable draftAccountStates =
      $DraftAccountStatesTable(this);
  late final $DraftsTable drafts = $DraftsTable(this);
  late final $PendingSyncItemsTable pendingSyncItems = $PendingSyncItemsTable(
    this,
  );
  late final $CachedEntriesTable cachedEntries = $CachedEntriesTable(this);
  late final $OfflineCacheStatesTable offlineCacheStates =
      $OfflineCacheStatesTable(this);
  late final Index draftsAccountUpdated = Index(
    'drafts_account_updated',
    'CREATE INDEX drafts_account_updated ON drafts (account_id, updated_at)',
  );
  late final Index pendingSyncItemsDraftPosition = Index(
    'pending_sync_items_draft_position',
    'CREATE INDEX pending_sync_items_draft_position ON pending_sync_items (draft_id, position)',
  );
  late final Index pendingSyncItemsStatus = Index(
    'pending_sync_items_status',
    'CREATE INDEX pending_sync_items_status ON pending_sync_items (status)',
  );
  late final Index cachedEntriesNotebookRecord = Index(
    'cached_entries_notebook_record',
    'CREATE INDEX cached_entries_notebook_record ON cached_entries (notebook_id, record_date, id)',
  );
  late final Index cachedEntriesNotebookScan = Index(
    'cached_entries_notebook_scan',
    'CREATE INDEX cached_entries_notebook_scan ON cached_entries (notebook_id, scan_id)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    draftAccountStates,
    drafts,
    pendingSyncItems,
    cachedEntries,
    offlineCacheStates,
    draftsAccountUpdated,
    pendingSyncItemsDraftPosition,
    pendingSyncItemsStatus,
    cachedEntriesNotebookRecord,
    cachedEntriesNotebookScan,
  ];
}

typedef $$DraftAccountStatesTableCreateCompanionBuilder =
    DraftAccountStatesCompanion Function({
      Value<int> id,
      required String accountId,
      required String apiOrigin,
      Value<String?> lastPersonalNotebookId,
    });
typedef $$DraftAccountStatesTableUpdateCompanionBuilder =
    DraftAccountStatesCompanion Function({
      Value<int> id,
      Value<String> accountId,
      Value<String> apiOrigin,
      Value<String?> lastPersonalNotebookId,
    });

class $$DraftAccountStatesTableFilterComposer
    extends Composer<_$DraftDatabase, $DraftAccountStatesTable> {
  $$DraftAccountStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get apiOrigin => $composableBuilder(
    column: $table.apiOrigin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPersonalNotebookId => $composableBuilder(
    column: $table.lastPersonalNotebookId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DraftAccountStatesTableOrderingComposer
    extends Composer<_$DraftDatabase, $DraftAccountStatesTable> {
  $$DraftAccountStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get apiOrigin => $composableBuilder(
    column: $table.apiOrigin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPersonalNotebookId => $composableBuilder(
    column: $table.lastPersonalNotebookId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DraftAccountStatesTableAnnotationComposer
    extends Composer<_$DraftDatabase, $DraftAccountStatesTable> {
  $$DraftAccountStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get apiOrigin =>
      $composableBuilder(column: $table.apiOrigin, builder: (column) => column);

  GeneratedColumn<String> get lastPersonalNotebookId => $composableBuilder(
    column: $table.lastPersonalNotebookId,
    builder: (column) => column,
  );
}

class $$DraftAccountStatesTableTableManager
    extends
        RootTableManager<
          _$DraftDatabase,
          $DraftAccountStatesTable,
          DraftAccountState,
          $$DraftAccountStatesTableFilterComposer,
          $$DraftAccountStatesTableOrderingComposer,
          $$DraftAccountStatesTableAnnotationComposer,
          $$DraftAccountStatesTableCreateCompanionBuilder,
          $$DraftAccountStatesTableUpdateCompanionBuilder,
          (
            DraftAccountState,
            BaseReferences<
              _$DraftDatabase,
              $DraftAccountStatesTable,
              DraftAccountState
            >,
          ),
          DraftAccountState,
          PrefetchHooks Function()
        > {
  $$DraftAccountStatesTableTableManager(
    _$DraftDatabase db,
    $DraftAccountStatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DraftAccountStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DraftAccountStatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DraftAccountStatesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> apiOrigin = const Value.absent(),
                Value<String?> lastPersonalNotebookId = const Value.absent(),
              }) => DraftAccountStatesCompanion(
                id: id,
                accountId: accountId,
                apiOrigin: apiOrigin,
                lastPersonalNotebookId: lastPersonalNotebookId,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String accountId,
                required String apiOrigin,
                Value<String?> lastPersonalNotebookId = const Value.absent(),
              }) => DraftAccountStatesCompanion.insert(
                id: id,
                accountId: accountId,
                apiOrigin: apiOrigin,
                lastPersonalNotebookId: lastPersonalNotebookId,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DraftAccountStatesTable, DraftAccountState>(
                    table,
                  ),
                  BaseReferences<
                    _$DraftDatabase,
                    $DraftAccountStatesTable,
                    DraftAccountState
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DraftAccountStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$DraftDatabase,
      $DraftAccountStatesTable,
      DraftAccountState,
      $$DraftAccountStatesTableFilterComposer,
      $$DraftAccountStatesTableOrderingComposer,
      $$DraftAccountStatesTableAnnotationComposer,
      $$DraftAccountStatesTableCreateCompanionBuilder,
      $$DraftAccountStatesTableUpdateCompanionBuilder,
      (
        DraftAccountState,
        BaseReferences<
          _$DraftDatabase,
          $DraftAccountStatesTable,
          DraftAccountState
        >,
      ),
      DraftAccountState,
      PrefetchHooks Function()
    >;
typedef $$DraftsTableCreateCompanionBuilder = DraftsCompanion Function({
  required String id,
  required String accountId,
  required String notebookId,
  required String recordDate,
  required String title,
  required String body,
  Value<String?> entryId,
  Value<int?> baseVersion,
  required int localRevision,
  required DateTime createdAt,
  required DateTime updatedAt,
  Value<int> rowid,
});
typedef $$DraftsTableUpdateCompanionBuilder = DraftsCompanion Function({
  Value<String> id,
  Value<String> accountId,
  Value<String> notebookId,
  Value<String> recordDate,
  Value<String> title,
  Value<String> body,
  Value<String?> entryId,
  Value<int?> baseVersion,
  Value<int> localRevision,
  Value<DateTime> createdAt,
  Value<DateTime> updatedAt,
  Value<int> rowid,
});

class $$DraftsTableFilterComposer
    extends Composer<_$DraftDatabase, $DraftsTable> {
  $$DraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get localRevision => $composableBuilder(
    column: $table.localRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DraftsTableOrderingComposer
    extends Composer<_$DraftDatabase, $DraftsTable> {
  $$DraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get localRevision => $composableBuilder(
    column: $table.localRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DraftsTableAnnotationComposer
    extends Composer<_$DraftDatabase, $DraftsTable> {
  $$DraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get entryId =>
      $composableBuilder(column: $table.entryId, builder: (column) => column);

  GeneratedColumn<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get localRevision => $composableBuilder(
    column: $table.localRevision,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$DraftsTableTableManager
    extends
        RootTableManager<
          _$DraftDatabase,
          $DraftsTable,
          Draft,
          $$DraftsTableFilterComposer,
          $$DraftsTableOrderingComposer,
          $$DraftsTableAnnotationComposer,
          $$DraftsTableCreateCompanionBuilder,
          $$DraftsTableUpdateCompanionBuilder,
          (Draft, BaseReferences<_$DraftDatabase, $DraftsTable, Draft>),
          Draft,
          PrefetchHooks Function()
        > {
  $$DraftsTableTableManager(_$DraftDatabase db, $DraftsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> notebookId = const Value.absent(),
                Value<String> recordDate = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String?> entryId = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                Value<int> localRevision = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DraftsCompanion(
                id: id,
                accountId: accountId,
                notebookId: notebookId,
                recordDate: recordDate,
                title: title,
                body: body,
                entryId: entryId,
                baseVersion: baseVersion,
                localRevision: localRevision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String notebookId,
                required String recordDate,
                required String title,
                required String body,
                Value<String?> entryId = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                required int localRevision,
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DraftsCompanion.insert(
                id: id,
                accountId: accountId,
                notebookId: notebookId,
                recordDate: recordDate,
                title: title,
                body: body,
                entryId: entryId,
                baseVersion: baseVersion,
                localRevision: localRevision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DraftsTable, Draft>(table),
                  BaseReferences<_$DraftDatabase, $DraftsTable, Draft>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$DraftDatabase,
      $DraftsTable,
      Draft,
      $$DraftsTableFilterComposer,
      $$DraftsTableOrderingComposer,
      $$DraftsTableAnnotationComposer,
      $$DraftsTableCreateCompanionBuilder,
      $$DraftsTableUpdateCompanionBuilder,
      (Draft, BaseReferences<_$DraftDatabase, $DraftsTable, Draft>),
      Draft,
      PrefetchHooks Function()
    >;
typedef $$PendingSyncItemsTableCreateCompanionBuilder =
    PendingSyncItemsCompanion Function({
      required String id,
      required String draftId,
      required int draftRevision,
      required DraftSyncOperation operation,
      required String notebookId,
      Value<String?> entryId,
      Value<int?> baseVersion,
      required String recordDate,
      required String title,
      required String body,
      required String idempotencyKey,
      required String requestSnapshot,
      required DraftSyncStatus status,
      required int position,
      Value<DateTime?> firstAttemptAt,
      Value<DateTime?> lastAttemptAt,
      Value<DateTime?> nextAttemptAt,
      Value<String?> lastErrorCode,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$PendingSyncItemsTableUpdateCompanionBuilder =
    PendingSyncItemsCompanion Function({
      Value<String> id,
      Value<String> draftId,
      Value<int> draftRevision,
      Value<DraftSyncOperation> operation,
      Value<String> notebookId,
      Value<String?> entryId,
      Value<int?> baseVersion,
      Value<String> recordDate,
      Value<String> title,
      Value<String> body,
      Value<String> idempotencyKey,
      Value<String> requestSnapshot,
      Value<DraftSyncStatus> status,
      Value<int> position,
      Value<DateTime?> firstAttemptAt,
      Value<DateTime?> lastAttemptAt,
      Value<DateTime?> nextAttemptAt,
      Value<String?> lastErrorCode,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$PendingSyncItemsTableFilterComposer
    extends Composer<_$DraftDatabase, $PendingSyncItemsTable> {
  $$PendingSyncItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get draftRevision => $composableBuilder(
    column: $table.draftRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DraftSyncOperation, DraftSyncOperation, String>
  get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get idempotencyKey => $composableBuilder(
    column: $table.idempotencyKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestSnapshot => $composableBuilder(
    column: $table.requestSnapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DraftSyncStatus, DraftSyncStatus, String>
  get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get firstAttemptAt => $composableBuilder(
    column: $table.firstAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PendingSyncItemsTableOrderingComposer
    extends Composer<_$DraftDatabase, $PendingSyncItemsTable> {
  $$PendingSyncItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get draftRevision => $composableBuilder(
    column: $table.draftRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get idempotencyKey => $composableBuilder(
    column: $table.idempotencyKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestSnapshot => $composableBuilder(
    column: $table.requestSnapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get firstAttemptAt => $composableBuilder(
    column: $table.firstAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PendingSyncItemsTableAnnotationComposer
    extends Composer<_$DraftDatabase, $PendingSyncItemsTable> {
  $$PendingSyncItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get draftId =>
      $composableBuilder(column: $table.draftId, builder: (column) => column);

  GeneratedColumn<int> get draftRevision => $composableBuilder(
    column: $table.draftRevision,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<DraftSyncOperation, String> get operation =>
      $composableBuilder(column: $table.operation, builder: (column) => column);

  GeneratedColumn<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entryId =>
      $composableBuilder(column: $table.entryId, builder: (column) => column);

  GeneratedColumn<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get idempotencyKey => $composableBuilder(
    column: $table.idempotencyKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get requestSnapshot => $composableBuilder(
    column: $table.requestSnapshot,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<DraftSyncStatus, String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<DateTime> get firstAttemptAt => $composableBuilder(
    column: $table.firstAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastErrorCode => $composableBuilder(
    column: $table.lastErrorCode,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PendingSyncItemsTableTableManager
    extends
        RootTableManager<
          _$DraftDatabase,
          $PendingSyncItemsTable,
          PendingSyncItem,
          $$PendingSyncItemsTableFilterComposer,
          $$PendingSyncItemsTableOrderingComposer,
          $$PendingSyncItemsTableAnnotationComposer,
          $$PendingSyncItemsTableCreateCompanionBuilder,
          $$PendingSyncItemsTableUpdateCompanionBuilder,
          (
            PendingSyncItem,
            BaseReferences<
              _$DraftDatabase,
              $PendingSyncItemsTable,
              PendingSyncItem
            >,
          ),
          PendingSyncItem,
          PrefetchHooks Function()
        > {
  $$PendingSyncItemsTableTableManager(
    _$DraftDatabase db,
    $PendingSyncItemsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingSyncItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingSyncItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingSyncItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> draftId = const Value.absent(),
                Value<int> draftRevision = const Value.absent(),
                Value<DraftSyncOperation> operation = const Value.absent(),
                Value<String> notebookId = const Value.absent(),
                Value<String?> entryId = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                Value<String> recordDate = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String> idempotencyKey = const Value.absent(),
                Value<String> requestSnapshot = const Value.absent(),
                Value<DraftSyncStatus> status = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<DateTime?> firstAttemptAt = const Value.absent(),
                Value<DateTime?> lastAttemptAt = const Value.absent(),
                Value<DateTime?> nextAttemptAt = const Value.absent(),
                Value<String?> lastErrorCode = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingSyncItemsCompanion(
                id: id,
                draftId: draftId,
                draftRevision: draftRevision,
                operation: operation,
                notebookId: notebookId,
                entryId: entryId,
                baseVersion: baseVersion,
                recordDate: recordDate,
                title: title,
                body: body,
                idempotencyKey: idempotencyKey,
                requestSnapshot: requestSnapshot,
                status: status,
                position: position,
                firstAttemptAt: firstAttemptAt,
                lastAttemptAt: lastAttemptAt,
                nextAttemptAt: nextAttemptAt,
                lastErrorCode: lastErrorCode,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String draftId,
                required int draftRevision,
                required DraftSyncOperation operation,
                required String notebookId,
                Value<String?> entryId = const Value.absent(),
                Value<int?> baseVersion = const Value.absent(),
                required String recordDate,
                required String title,
                required String body,
                required String idempotencyKey,
                required String requestSnapshot,
                required DraftSyncStatus status,
                required int position,
                Value<DateTime?> firstAttemptAt = const Value.absent(),
                Value<DateTime?> lastAttemptAt = const Value.absent(),
                Value<DateTime?> nextAttemptAt = const Value.absent(),
                Value<String?> lastErrorCode = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PendingSyncItemsCompanion.insert(
                id: id,
                draftId: draftId,
                draftRevision: draftRevision,
                operation: operation,
                notebookId: notebookId,
                entryId: entryId,
                baseVersion: baseVersion,
                recordDate: recordDate,
                title: title,
                body: body,
                idempotencyKey: idempotencyKey,
                requestSnapshot: requestSnapshot,
                status: status,
                position: position,
                firstAttemptAt: firstAttemptAt,
                lastAttemptAt: lastAttemptAt,
                nextAttemptAt: nextAttemptAt,
                lastErrorCode: lastErrorCode,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PendingSyncItemsTable, PendingSyncItem>(table),
                  BaseReferences<
                    _$DraftDatabase,
                    $PendingSyncItemsTable,
                    PendingSyncItem
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PendingSyncItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$DraftDatabase,
      $PendingSyncItemsTable,
      PendingSyncItem,
      $$PendingSyncItemsTableFilterComposer,
      $$PendingSyncItemsTableOrderingComposer,
      $$PendingSyncItemsTableAnnotationComposer,
      $$PendingSyncItemsTableCreateCompanionBuilder,
      $$PendingSyncItemsTableUpdateCompanionBuilder,
      (
        PendingSyncItem,
        BaseReferences<
          _$DraftDatabase,
          $PendingSyncItemsTable,
          PendingSyncItem
        >,
      ),
      PendingSyncItem,
      PrefetchHooks Function()
    >;
typedef $$CachedEntriesTableCreateCompanionBuilder =
    CachedEntriesCompanion Function({
      required String id,
      required String notebookId,
      required String recordDate,
      required String title,
      required String body,
      required int version,
      required DateTime createdAt,
      required DateTime updatedAt,
      required bool isAuthor,
      required int scanId,
      Value<int> rowid,
    });
typedef $$CachedEntriesTableUpdateCompanionBuilder =
    CachedEntriesCompanion Function({
      Value<String> id,
      Value<String> notebookId,
      Value<String> recordDate,
      Value<String> title,
      Value<String> body,
      Value<int> version,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<bool> isAuthor,
      Value<int> scanId,
      Value<int> rowid,
    });

class $$CachedEntriesTableFilterComposer
    extends Composer<_$DraftDatabase, $CachedEntriesTable> {
  $$CachedEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isAuthor => $composableBuilder(
    column: $table.isAuthor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scanId => $composableBuilder(
    column: $table.scanId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CachedEntriesTableOrderingComposer
    extends Composer<_$DraftDatabase, $CachedEntriesTable> {
  $$CachedEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isAuthor => $composableBuilder(
    column: $table.isAuthor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scanId => $composableBuilder(
    column: $table.scanId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CachedEntriesTableAnnotationComposer
    extends Composer<_$DraftDatabase, $CachedEntriesTable> {
  $$CachedEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recordDate => $composableBuilder(
    column: $table.recordDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<bool> get isAuthor =>
      $composableBuilder(column: $table.isAuthor, builder: (column) => column);

  GeneratedColumn<int> get scanId =>
      $composableBuilder(column: $table.scanId, builder: (column) => column);
}

class $$CachedEntriesTableTableManager
    extends
        RootTableManager<
          _$DraftDatabase,
          $CachedEntriesTable,
          CachedEntry,
          $$CachedEntriesTableFilterComposer,
          $$CachedEntriesTableOrderingComposer,
          $$CachedEntriesTableAnnotationComposer,
          $$CachedEntriesTableCreateCompanionBuilder,
          $$CachedEntriesTableUpdateCompanionBuilder,
          (
            CachedEntry,
            BaseReferences<_$DraftDatabase, $CachedEntriesTable, CachedEntry>,
          ),
          CachedEntry,
          PrefetchHooks Function()
        > {
  $$CachedEntriesTableTableManager(
    _$DraftDatabase db,
    $CachedEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CachedEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CachedEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CachedEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> notebookId = const Value.absent(),
                Value<String> recordDate = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<bool> isAuthor = const Value.absent(),
                Value<int> scanId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CachedEntriesCompanion(
                id: id,
                notebookId: notebookId,
                recordDate: recordDate,
                title: title,
                body: body,
                version: version,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isAuthor: isAuthor,
                scanId: scanId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String notebookId,
                required String recordDate,
                required String title,
                required String body,
                required int version,
                required DateTime createdAt,
                required DateTime updatedAt,
                required bool isAuthor,
                required int scanId,
                Value<int> rowid = const Value.absent(),
              }) => CachedEntriesCompanion.insert(
                id: id,
                notebookId: notebookId,
                recordDate: recordDate,
                title: title,
                body: body,
                version: version,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isAuthor: isAuthor,
                scanId: scanId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CachedEntriesTable, CachedEntry>(table),
                  BaseReferences<
                    _$DraftDatabase,
                    $CachedEntriesTable,
                    CachedEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CachedEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$DraftDatabase,
      $CachedEntriesTable,
      CachedEntry,
      $$CachedEntriesTableFilterComposer,
      $$CachedEntriesTableOrderingComposer,
      $$CachedEntriesTableAnnotationComposer,
      $$CachedEntriesTableCreateCompanionBuilder,
      $$CachedEntriesTableUpdateCompanionBuilder,
      (
        CachedEntry,
        BaseReferences<_$DraftDatabase, $CachedEntriesTable, CachedEntry>,
      ),
      CachedEntry,
      PrefetchHooks Function()
    >;
typedef $$OfflineCacheStatesTableCreateCompanionBuilder =
    OfflineCacheStatesCompanion Function({
      Value<int> id,
      Value<String?> notebookId,
      Value<int> scanId,
      Value<DateTime?> completedAt,
    });
typedef $$OfflineCacheStatesTableUpdateCompanionBuilder =
    OfflineCacheStatesCompanion Function({
      Value<int> id,
      Value<String?> notebookId,
      Value<int> scanId,
      Value<DateTime?> completedAt,
    });

class $$OfflineCacheStatesTableFilterComposer
    extends Composer<_$DraftDatabase, $OfflineCacheStatesTable> {
  $$OfflineCacheStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get scanId => $composableBuilder(
    column: $table.scanId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfflineCacheStatesTableOrderingComposer
    extends Composer<_$DraftDatabase, $OfflineCacheStatesTable> {
  $$OfflineCacheStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get scanId => $composableBuilder(
    column: $table.scanId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfflineCacheStatesTableAnnotationComposer
    extends Composer<_$DraftDatabase, $OfflineCacheStatesTable> {
  $$OfflineCacheStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get notebookId => $composableBuilder(
    column: $table.notebookId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get scanId =>
      $composableBuilder(column: $table.scanId, builder: (column) => column);

  GeneratedColumn<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );
}

class $$OfflineCacheStatesTableTableManager
    extends
        RootTableManager<
          _$DraftDatabase,
          $OfflineCacheStatesTable,
          OfflineCacheState,
          $$OfflineCacheStatesTableFilterComposer,
          $$OfflineCacheStatesTableOrderingComposer,
          $$OfflineCacheStatesTableAnnotationComposer,
          $$OfflineCacheStatesTableCreateCompanionBuilder,
          $$OfflineCacheStatesTableUpdateCompanionBuilder,
          (
            OfflineCacheState,
            BaseReferences<
              _$DraftDatabase,
              $OfflineCacheStatesTable,
              OfflineCacheState
            >,
          ),
          OfflineCacheState,
          PrefetchHooks Function()
        > {
  $$OfflineCacheStatesTableTableManager(
    _$DraftDatabase db,
    $OfflineCacheStatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfflineCacheStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfflineCacheStatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfflineCacheStatesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> notebookId = const Value.absent(),
                Value<int> scanId = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
              }) => OfflineCacheStatesCompanion(
                id: id,
                notebookId: notebookId,
                scanId: scanId,
                completedAt: completedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> notebookId = const Value.absent(),
                Value<int> scanId = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
              }) => OfflineCacheStatesCompanion.insert(
                id: id,
                notebookId: notebookId,
                scanId: scanId,
                completedAt: completedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfflineCacheStatesTable, OfflineCacheState>(
                    table,
                  ),
                  BaseReferences<
                    _$DraftDatabase,
                    $OfflineCacheStatesTable,
                    OfflineCacheState
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfflineCacheStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$DraftDatabase,
      $OfflineCacheStatesTable,
      OfflineCacheState,
      $$OfflineCacheStatesTableFilterComposer,
      $$OfflineCacheStatesTableOrderingComposer,
      $$OfflineCacheStatesTableAnnotationComposer,
      $$OfflineCacheStatesTableCreateCompanionBuilder,
      $$OfflineCacheStatesTableUpdateCompanionBuilder,
      (
        OfflineCacheState,
        BaseReferences<
          _$DraftDatabase,
          $OfflineCacheStatesTable,
          OfflineCacheState
        >,
      ),
      OfflineCacheState,
      PrefetchHooks Function()
    >;

class $DraftDatabaseManager {
  final _$DraftDatabase _db;
  $DraftDatabaseManager(this._db);
  $$DraftAccountStatesTableTableManager get draftAccountStates =>
      $$DraftAccountStatesTableTableManager(_db, _db.draftAccountStates);
  $$DraftsTableTableManager get drafts =>
      $$DraftsTableTableManager(_db, _db.drafts);
  $$PendingSyncItemsTableTableManager get pendingSyncItems =>
      $$PendingSyncItemsTableTableManager(_db, _db.pendingSyncItems);
  $$CachedEntriesTableTableManager get cachedEntries =>
      $$CachedEntriesTableTableManager(_db, _db.cachedEntries);
  $$OfflineCacheStatesTableTableManager get offlineCacheStates =>
      $$OfflineCacheStatesTableTableManager(_db, _db.offlineCacheStates);
}
