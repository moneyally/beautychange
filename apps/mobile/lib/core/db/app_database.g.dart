// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ProjectsTable extends Projects
    with TableInfo<$ProjectsTable, ProjectRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProjectsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourcePathMeta = const VerificationMeta(
    'sourcePath',
  );
  @override
  late final GeneratedColumn<String> sourcePath = GeneratedColumn<String>(
    'source_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stackJsonMeta = const VerificationMeta(
    'stackJson',
  );
  @override
  late final GeneratedColumn<String> stackJson = GeneratedColumn<String>(
    'stack_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _exportedHashMeta = const VerificationMeta(
    'exportedHash',
  );
  @override
  late final GeneratedColumn<String> exportedHash = GeneratedColumn<String>(
    'exported_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _exportedKeyMeta = const VerificationMeta(
    'exportedKey',
  );
  @override
  late final GeneratedColumn<String> exportedKey = GeneratedColumn<String>(
    'exported_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    sourcePath,
    stackJson,
    createdAt,
    updatedAt,
    exportedHash,
    exportedKey,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'projects';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProjectRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('source_path')) {
      context.handle(
        _sourcePathMeta,
        sourcePath.isAcceptableOrUnknown(data['source_path']!, _sourcePathMeta),
      );
    } else if (isInserting) {
      context.missing(_sourcePathMeta);
    }
    if (data.containsKey('stack_json')) {
      context.handle(
        _stackJsonMeta,
        stackJson.isAcceptableOrUnknown(data['stack_json']!, _stackJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_stackJsonMeta);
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
    if (data.containsKey('exported_hash')) {
      context.handle(
        _exportedHashMeta,
        exportedHash.isAcceptableOrUnknown(
          data['exported_hash']!,
          _exportedHashMeta,
        ),
      );
    }
    if (data.containsKey('exported_key')) {
      context.handle(
        _exportedKeyMeta,
        exportedKey.isAcceptableOrUnknown(
          data['exported_key']!,
          _exportedKeyMeta,
        ),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProjectRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProjectRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      sourcePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_path'],
      )!,
      stackJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stack_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      exportedHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exported_hash'],
      ),
      exportedKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exported_key'],
      ),
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $ProjectsTable createAlias(String alias) {
    return $ProjectsTable(attachedDatabase, alias);
  }
}

class ProjectRow extends DataClass implements Insertable<ProjectRow> {
  final String id;
  final String? name;
  final String sourcePath;

  /// EditStack JSON (자기 schemaVersion 을 들고 있다).
  final String stackJson;
  final int createdAt;
  final int updatedAt;
  final String? exportedHash;
  final String? exportedKey;

  /// 휴지통에 넣은 시각. null = 살아 있음.
  final int? deletedAt;
  const ProjectRow({
    required this.id,
    this.name,
    required this.sourcePath,
    required this.stackJson,
    required this.createdAt,
    required this.updatedAt,
    this.exportedHash,
    this.exportedKey,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    map['source_path'] = Variable<String>(sourcePath);
    map['stack_json'] = Variable<String>(stackJson);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || exportedHash != null) {
      map['exported_hash'] = Variable<String>(exportedHash);
    }
    if (!nullToAbsent || exportedKey != null) {
      map['exported_key'] = Variable<String>(exportedKey);
    }
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    return map;
  }

  ProjectsCompanion toCompanion(bool nullToAbsent) {
    return ProjectsCompanion(
      id: Value(id),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      sourcePath: Value(sourcePath),
      stackJson: Value(stackJson),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      exportedHash: exportedHash == null && nullToAbsent
          ? const Value.absent()
          : Value(exportedHash),
      exportedKey: exportedKey == null && nullToAbsent
          ? const Value.absent()
          : Value(exportedKey),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory ProjectRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProjectRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String?>(json['name']),
      sourcePath: serializer.fromJson<String>(json['sourcePath']),
      stackJson: serializer.fromJson<String>(json['stackJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      exportedHash: serializer.fromJson<String?>(json['exportedHash']),
      exportedKey: serializer.fromJson<String?>(json['exportedKey']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String?>(name),
      'sourcePath': serializer.toJson<String>(sourcePath),
      'stackJson': serializer.toJson<String>(stackJson),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'exportedHash': serializer.toJson<String?>(exportedHash),
      'exportedKey': serializer.toJson<String?>(exportedKey),
      'deletedAt': serializer.toJson<int?>(deletedAt),
    };
  }

  ProjectRow copyWith({
    String? id,
    Value<String?> name = const Value.absent(),
    String? sourcePath,
    String? stackJson,
    int? createdAt,
    int? updatedAt,
    Value<String?> exportedHash = const Value.absent(),
    Value<String?> exportedKey = const Value.absent(),
    Value<int?> deletedAt = const Value.absent(),
  }) => ProjectRow(
    id: id ?? this.id,
    name: name.present ? name.value : this.name,
    sourcePath: sourcePath ?? this.sourcePath,
    stackJson: stackJson ?? this.stackJson,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    exportedHash: exportedHash.present ? exportedHash.value : this.exportedHash,
    exportedKey: exportedKey.present ? exportedKey.value : this.exportedKey,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  ProjectRow copyWithCompanion(ProjectsCompanion data) {
    return ProjectRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      sourcePath: data.sourcePath.present
          ? data.sourcePath.value
          : this.sourcePath,
      stackJson: data.stackJson.present ? data.stackJson.value : this.stackJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      exportedHash: data.exportedHash.present
          ? data.exportedHash.value
          : this.exportedHash,
      exportedKey: data.exportedKey.present
          ? data.exportedKey.value
          : this.exportedKey,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProjectRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sourcePath: $sourcePath, ')
          ..write('stackJson: $stackJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('exportedHash: $exportedHash, ')
          ..write('exportedKey: $exportedKey, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    sourcePath,
    stackJson,
    createdAt,
    updatedAt,
    exportedHash,
    exportedKey,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProjectRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.sourcePath == this.sourcePath &&
          other.stackJson == this.stackJson &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.exportedHash == this.exportedHash &&
          other.exportedKey == this.exportedKey &&
          other.deletedAt == this.deletedAt);
}

class ProjectsCompanion extends UpdateCompanion<ProjectRow> {
  final Value<String> id;
  final Value<String?> name;
  final Value<String> sourcePath;
  final Value<String> stackJson;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<String?> exportedHash;
  final Value<String?> exportedKey;
  final Value<int?> deletedAt;
  final Value<int> rowid;
  const ProjectsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.sourcePath = const Value.absent(),
    this.stackJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.exportedHash = const Value.absent(),
    this.exportedKey = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProjectsCompanion.insert({
    required String id,
    this.name = const Value.absent(),
    required String sourcePath,
    required String stackJson,
    required int createdAt,
    required int updatedAt,
    this.exportedHash = const Value.absent(),
    this.exportedKey = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sourcePath = Value(sourcePath),
       stackJson = Value(stackJson),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<ProjectRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? sourcePath,
    Expression<String>? stackJson,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<String>? exportedHash,
    Expression<String>? exportedKey,
    Expression<int>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (sourcePath != null) 'source_path': sourcePath,
      if (stackJson != null) 'stack_json': stackJson,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (exportedHash != null) 'exported_hash': exportedHash,
      if (exportedKey != null) 'exported_key': exportedKey,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProjectsCompanion copyWith({
    Value<String>? id,
    Value<String?>? name,
    Value<String>? sourcePath,
    Value<String>? stackJson,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<String?>? exportedHash,
    Value<String?>? exportedKey,
    Value<int?>? deletedAt,
    Value<int>? rowid,
  }) {
    return ProjectsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      sourcePath: sourcePath ?? this.sourcePath,
      stackJson: stackJson ?? this.stackJson,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      exportedHash: exportedHash ?? this.exportedHash,
      exportedKey: exportedKey ?? this.exportedKey,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (sourcePath.present) {
      map['source_path'] = Variable<String>(sourcePath.value);
    }
    if (stackJson.present) {
      map['stack_json'] = Variable<String>(stackJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (exportedHash.present) {
      map['exported_hash'] = Variable<String>(exportedHash.value);
    }
    if (exportedKey.present) {
      map['exported_key'] = Variable<String>(exportedKey.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProjectsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sourcePath: $sourcePath, ')
          ..write('stackJson: $stackJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('exportedHash: $exportedHash, ')
          ..write('exportedKey: $exportedKey, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiJobsTable extends AiJobs with TableInfo<$AiJobsTable, AiJobRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiJobsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _jobIdMeta = const VerificationMeta('jobId');
  @override
  late final GeneratedColumn<String> jobId = GeneratedColumn<String>(
    'job_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _templateMeta = const VerificationMeta(
    'template',
  );
  @override
  late final GeneratedColumn<String> template = GeneratedColumn<String>(
    'template',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [jobId, template, createdAt, status];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_jobs';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiJobRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('job_id')) {
      context.handle(
        _jobIdMeta,
        jobId.isAcceptableOrUnknown(data['job_id']!, _jobIdMeta),
      );
    } else if (isInserting) {
      context.missing(_jobIdMeta);
    }
    if (data.containsKey('template')) {
      context.handle(
        _templateMeta,
        template.isAcceptableOrUnknown(data['template']!, _templateMeta),
      );
    } else if (isInserting) {
      context.missing(_templateMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {jobId};
  @override
  AiJobRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiJobRow(
      jobId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}job_id'],
      )!,
      template: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}template'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $AiJobsTable createAlias(String alias) {
    return $AiJobsTable(attachedDatabase, alias);
  }
}

class AiJobRow extends DataClass implements Insertable<AiJobRow> {
  final String jobId;
  final String template;
  final int createdAt;

  /// pending | done | failed | blocked | expired
  final String status;
  const AiJobRow({
    required this.jobId,
    required this.template,
    required this.createdAt,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['job_id'] = Variable<String>(jobId);
    map['template'] = Variable<String>(template);
    map['created_at'] = Variable<int>(createdAt);
    map['status'] = Variable<String>(status);
    return map;
  }

  AiJobsCompanion toCompanion(bool nullToAbsent) {
    return AiJobsCompanion(
      jobId: Value(jobId),
      template: Value(template),
      createdAt: Value(createdAt),
      status: Value(status),
    );
  }

  factory AiJobRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiJobRow(
      jobId: serializer.fromJson<String>(json['jobId']),
      template: serializer.fromJson<String>(json['template']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'jobId': serializer.toJson<String>(jobId),
      'template': serializer.toJson<String>(template),
      'createdAt': serializer.toJson<int>(createdAt),
      'status': serializer.toJson<String>(status),
    };
  }

  AiJobRow copyWith({
    String? jobId,
    String? template,
    int? createdAt,
    String? status,
  }) => AiJobRow(
    jobId: jobId ?? this.jobId,
    template: template ?? this.template,
    createdAt: createdAt ?? this.createdAt,
    status: status ?? this.status,
  );
  AiJobRow copyWithCompanion(AiJobsCompanion data) {
    return AiJobRow(
      jobId: data.jobId.present ? data.jobId.value : this.jobId,
      template: data.template.present ? data.template.value : this.template,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiJobRow(')
          ..write('jobId: $jobId, ')
          ..write('template: $template, ')
          ..write('createdAt: $createdAt, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(jobId, template, createdAt, status);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiJobRow &&
          other.jobId == this.jobId &&
          other.template == this.template &&
          other.createdAt == this.createdAt &&
          other.status == this.status);
}

class AiJobsCompanion extends UpdateCompanion<AiJobRow> {
  final Value<String> jobId;
  final Value<String> template;
  final Value<int> createdAt;
  final Value<String> status;
  final Value<int> rowid;
  const AiJobsCompanion({
    this.jobId = const Value.absent(),
    this.template = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiJobsCompanion.insert({
    required String jobId,
    required String template,
    required int createdAt,
    required String status,
    this.rowid = const Value.absent(),
  }) : jobId = Value(jobId),
       template = Value(template),
       createdAt = Value(createdAt),
       status = Value(status);
  static Insertable<AiJobRow> custom({
    Expression<String>? jobId,
    Expression<String>? template,
    Expression<int>? createdAt,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (jobId != null) 'job_id': jobId,
      if (template != null) 'template': template,
      if (createdAt != null) 'created_at': createdAt,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiJobsCompanion copyWith({
    Value<String>? jobId,
    Value<String>? template,
    Value<int>? createdAt,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return AiJobsCompanion(
      jobId: jobId ?? this.jobId,
      template: template ?? this.template,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (jobId.present) {
      map['job_id'] = Variable<String>(jobId.value);
    }
    if (template.present) {
      map['template'] = Variable<String>(template.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiJobsCompanion(')
          ..write('jobId: $jobId, ')
          ..write('template: $template, ')
          ..write('createdAt: $createdAt, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiJobImagesTable extends AiJobImages
    with TableInfo<$AiJobImagesTable, AiJobImageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiJobImagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _jobIdMeta = const VerificationMeta('jobId');
  @override
  late final GeneratedColumn<String> jobId = GeneratedColumn<String>(
    'job_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES ai_jobs (job_id) ON DELETE CASCADE',
    ),
  );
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
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [jobId, position, path];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_job_images';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiJobImageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('job_id')) {
      context.handle(
        _jobIdMeta,
        jobId.isAcceptableOrUnknown(data['job_id']!, _jobIdMeta),
      );
    } else if (isInserting) {
      context.missing(_jobIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {jobId, position};
  @override
  AiJobImageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiJobImageRow(
      jobId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}job_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
    );
  }

  @override
  $AiJobImagesTable createAlias(String alias) {
    return $AiJobImagesTable(attachedDatabase, alias);
  }
}

class AiJobImageRow extends DataClass implements Insertable<AiJobImageRow> {
  final String jobId;
  final int position;
  final String path;
  const AiJobImageRow({
    required this.jobId,
    required this.position,
    required this.path,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['job_id'] = Variable<String>(jobId);
    map['position'] = Variable<int>(position);
    map['path'] = Variable<String>(path);
    return map;
  }

  AiJobImagesCompanion toCompanion(bool nullToAbsent) {
    return AiJobImagesCompanion(
      jobId: Value(jobId),
      position: Value(position),
      path: Value(path),
    );
  }

  factory AiJobImageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiJobImageRow(
      jobId: serializer.fromJson<String>(json['jobId']),
      position: serializer.fromJson<int>(json['position']),
      path: serializer.fromJson<String>(json['path']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'jobId': serializer.toJson<String>(jobId),
      'position': serializer.toJson<int>(position),
      'path': serializer.toJson<String>(path),
    };
  }

  AiJobImageRow copyWith({String? jobId, int? position, String? path}) =>
      AiJobImageRow(
        jobId: jobId ?? this.jobId,
        position: position ?? this.position,
        path: path ?? this.path,
      );
  AiJobImageRow copyWithCompanion(AiJobImagesCompanion data) {
    return AiJobImageRow(
      jobId: data.jobId.present ? data.jobId.value : this.jobId,
      position: data.position.present ? data.position.value : this.position,
      path: data.path.present ? data.path.value : this.path,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiJobImageRow(')
          ..write('jobId: $jobId, ')
          ..write('position: $position, ')
          ..write('path: $path')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(jobId, position, path);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiJobImageRow &&
          other.jobId == this.jobId &&
          other.position == this.position &&
          other.path == this.path);
}

class AiJobImagesCompanion extends UpdateCompanion<AiJobImageRow> {
  final Value<String> jobId;
  final Value<int> position;
  final Value<String> path;
  final Value<int> rowid;
  const AiJobImagesCompanion({
    this.jobId = const Value.absent(),
    this.position = const Value.absent(),
    this.path = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiJobImagesCompanion.insert({
    required String jobId,
    required int position,
    required String path,
    this.rowid = const Value.absent(),
  }) : jobId = Value(jobId),
       position = Value(position),
       path = Value(path);
  static Insertable<AiJobImageRow> custom({
    Expression<String>? jobId,
    Expression<int>? position,
    Expression<String>? path,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (jobId != null) 'job_id': jobId,
      if (position != null) 'position': position,
      if (path != null) 'path': path,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiJobImagesCompanion copyWith({
    Value<String>? jobId,
    Value<int>? position,
    Value<String>? path,
    Value<int>? rowid,
  }) {
    return AiJobImagesCompanion(
      jobId: jobId ?? this.jobId,
      position: position ?? this.position,
      path: path ?? this.path,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (jobId.present) {
      map['job_id'] = Variable<String>(jobId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiJobImagesCompanion(')
          ..write('jobId: $jobId, ')
          ..write('position: $position, ')
          ..write('path: $path, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TemplateMarksTable extends TemplateMarks
    with TableInfo<$TemplateMarksTable, TemplateMarkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TemplateMarksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _favoriteAtMeta = const VerificationMeta(
    'favoriteAt',
  );
  @override
  late final GeneratedColumn<int> favoriteAt = GeneratedColumn<int>(
    'favorite_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _usedAtMeta = const VerificationMeta('usedAt');
  @override
  late final GeneratedColumn<int> usedAt = GeneratedColumn<int>(
    'used_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [key, favoriteAt, usedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'template_marks';
  @override
  VerificationContext validateIntegrity(
    Insertable<TemplateMarkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('favorite_at')) {
      context.handle(
        _favoriteAtMeta,
        favoriteAt.isAcceptableOrUnknown(data['favorite_at']!, _favoriteAtMeta),
      );
    }
    if (data.containsKey('used_at')) {
      context.handle(
        _usedAtMeta,
        usedAt.isAcceptableOrUnknown(data['used_at']!, _usedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  TemplateMarkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TemplateMarkRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      favoriteAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}favorite_at'],
      ),
      usedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}used_at'],
      ),
    );
  }

  @override
  $TemplateMarksTable createAlias(String alias) {
    return $TemplateMarksTable(attachedDatabase, alias);
  }
}

class TemplateMarkRow extends DataClass implements Insertable<TemplateMarkRow> {
  final String key;
  final int? favoriteAt;
  final int? usedAt;
  const TemplateMarkRow({required this.key, this.favoriteAt, this.usedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    if (!nullToAbsent || favoriteAt != null) {
      map['favorite_at'] = Variable<int>(favoriteAt);
    }
    if (!nullToAbsent || usedAt != null) {
      map['used_at'] = Variable<int>(usedAt);
    }
    return map;
  }

  TemplateMarksCompanion toCompanion(bool nullToAbsent) {
    return TemplateMarksCompanion(
      key: Value(key),
      favoriteAt: favoriteAt == null && nullToAbsent
          ? const Value.absent()
          : Value(favoriteAt),
      usedAt: usedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(usedAt),
    );
  }

  factory TemplateMarkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TemplateMarkRow(
      key: serializer.fromJson<String>(json['key']),
      favoriteAt: serializer.fromJson<int?>(json['favoriteAt']),
      usedAt: serializer.fromJson<int?>(json['usedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'favoriteAt': serializer.toJson<int?>(favoriteAt),
      'usedAt': serializer.toJson<int?>(usedAt),
    };
  }

  TemplateMarkRow copyWith({
    String? key,
    Value<int?> favoriteAt = const Value.absent(),
    Value<int?> usedAt = const Value.absent(),
  }) => TemplateMarkRow(
    key: key ?? this.key,
    favoriteAt: favoriteAt.present ? favoriteAt.value : this.favoriteAt,
    usedAt: usedAt.present ? usedAt.value : this.usedAt,
  );
  TemplateMarkRow copyWithCompanion(TemplateMarksCompanion data) {
    return TemplateMarkRow(
      key: data.key.present ? data.key.value : this.key,
      favoriteAt: data.favoriteAt.present
          ? data.favoriteAt.value
          : this.favoriteAt,
      usedAt: data.usedAt.present ? data.usedAt.value : this.usedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TemplateMarkRow(')
          ..write('key: $key, ')
          ..write('favoriteAt: $favoriteAt, ')
          ..write('usedAt: $usedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, favoriteAt, usedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TemplateMarkRow &&
          other.key == this.key &&
          other.favoriteAt == this.favoriteAt &&
          other.usedAt == this.usedAt);
}

class TemplateMarksCompanion extends UpdateCompanion<TemplateMarkRow> {
  final Value<String> key;
  final Value<int?> favoriteAt;
  final Value<int?> usedAt;
  final Value<int> rowid;
  const TemplateMarksCompanion({
    this.key = const Value.absent(),
    this.favoriteAt = const Value.absent(),
    this.usedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TemplateMarksCompanion.insert({
    required String key,
    this.favoriteAt = const Value.absent(),
    this.usedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : key = Value(key);
  static Insertable<TemplateMarkRow> custom({
    Expression<String>? key,
    Expression<int>? favoriteAt,
    Expression<int>? usedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (favoriteAt != null) 'favorite_at': favoriteAt,
      if (usedAt != null) 'used_at': usedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TemplateMarksCompanion copyWith({
    Value<String>? key,
    Value<int?>? favoriteAt,
    Value<int?>? usedAt,
    Value<int>? rowid,
  }) {
    return TemplateMarksCompanion(
      key: key ?? this.key,
      favoriteAt: favoriteAt ?? this.favoriteAt,
      usedAt: usedAt ?? this.usedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (favoriteAt.present) {
      map['favorite_at'] = Variable<int>(favoriteAt.value);
    }
    if (usedAt.present) {
      map['used_at'] = Variable<int>(usedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TemplateMarksCompanion(')
          ..write('key: $key, ')
          ..write('favoriteAt: $favoriteAt, ')
          ..write('usedAt: $usedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PresetsTable extends Presets with TableInfo<$PresetsTable, PresetRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PresetsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _presetJsonMeta = const VerificationMeta(
    'presetJson',
  );
  @override
  late final GeneratedColumn<String> presetJson = GeneratedColumn<String>(
    'preset_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, presetJson, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'presets';
  @override
  VerificationContext validateIntegrity(
    Insertable<PresetRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('preset_json')) {
      context.handle(
        _presetJsonMeta,
        presetJson.isAcceptableOrUnknown(data['preset_json']!, _presetJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_presetJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PresetRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PresetRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      presetJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}preset_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PresetsTable createAlias(String alias) {
    return $PresetsTable(attachedDatabase, alias);
  }
}

class PresetRow extends DataClass implements Insertable<PresetRow> {
  final String id;
  final String name;

  /// BeautyPreset JSON (자기 버전 `v` 를 들고 있다).
  final String presetJson;
  final int createdAt;
  const PresetRow({
    required this.id,
    required this.name,
    required this.presetJson,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['preset_json'] = Variable<String>(presetJson);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  PresetsCompanion toCompanion(bool nullToAbsent) {
    return PresetsCompanion(
      id: Value(id),
      name: Value(name),
      presetJson: Value(presetJson),
      createdAt: Value(createdAt),
    );
  }

  factory PresetRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PresetRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      presetJson: serializer.fromJson<String>(json['presetJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'presetJson': serializer.toJson<String>(presetJson),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  PresetRow copyWith({
    String? id,
    String? name,
    String? presetJson,
    int? createdAt,
  }) => PresetRow(
    id: id ?? this.id,
    name: name ?? this.name,
    presetJson: presetJson ?? this.presetJson,
    createdAt: createdAt ?? this.createdAt,
  );
  PresetRow copyWithCompanion(PresetsCompanion data) {
    return PresetRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      presetJson: data.presetJson.present
          ? data.presetJson.value
          : this.presetJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PresetRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('presetJson: $presetJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, presetJson, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PresetRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.presetJson == this.presetJson &&
          other.createdAt == this.createdAt);
}

class PresetsCompanion extends UpdateCompanion<PresetRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> presetJson;
  final Value<int> createdAt;
  final Value<int> rowid;
  const PresetsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.presetJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PresetsCompanion.insert({
    required String id,
    required String name,
    required String presetJson,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       presetJson = Value(presetJson),
       createdAt = Value(createdAt);
  static Insertable<PresetRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? presetJson,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (presetJson != null) 'preset_json': presetJson,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PresetsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? presetJson,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return PresetsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      presetJson: presetJson ?? this.presetJson,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (presetJson.present) {
      map['preset_json'] = Variable<String>(presetJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PresetsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('presetJson: $presetJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MyEffectsTable extends MyEffects
    with TableInfo<$MyEffectsTable, MyEffectRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MyEffectsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _effectJsonMeta = const VerificationMeta(
    'effectJson',
  );
  @override
  late final GeneratedColumn<String> effectJson = GeneratedColumn<String>(
    'effect_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, effectJson, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'my_effects';
  @override
  VerificationContext validateIntegrity(
    Insertable<MyEffectRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('effect_json')) {
      context.handle(
        _effectJsonMeta,
        effectJson.isAcceptableOrUnknown(data['effect_json']!, _effectJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_effectJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MyEffectRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MyEffectRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      effectJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}effect_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MyEffectsTable createAlias(String alias) {
    return $MyEffectsTable(attachedDatabase, alias);
  }
}

class MyEffectRow extends DataClass implements Insertable<MyEffectRow> {
  final String id;
  final String name;

  /// SavedLook JSON (자기 버전 `v` 를 들고 있다).
  final String effectJson;
  final int createdAt;
  const MyEffectRow({
    required this.id,
    required this.name,
    required this.effectJson,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['effect_json'] = Variable<String>(effectJson);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  MyEffectsCompanion toCompanion(bool nullToAbsent) {
    return MyEffectsCompanion(
      id: Value(id),
      name: Value(name),
      effectJson: Value(effectJson),
      createdAt: Value(createdAt),
    );
  }

  factory MyEffectRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MyEffectRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      effectJson: serializer.fromJson<String>(json['effectJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'effectJson': serializer.toJson<String>(effectJson),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  MyEffectRow copyWith({
    String? id,
    String? name,
    String? effectJson,
    int? createdAt,
  }) => MyEffectRow(
    id: id ?? this.id,
    name: name ?? this.name,
    effectJson: effectJson ?? this.effectJson,
    createdAt: createdAt ?? this.createdAt,
  );
  MyEffectRow copyWithCompanion(MyEffectsCompanion data) {
    return MyEffectRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      effectJson: data.effectJson.present
          ? data.effectJson.value
          : this.effectJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MyEffectRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('effectJson: $effectJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, effectJson, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MyEffectRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.effectJson == this.effectJson &&
          other.createdAt == this.createdAt);
}

class MyEffectsCompanion extends UpdateCompanion<MyEffectRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> effectJson;
  final Value<int> createdAt;
  final Value<int> rowid;
  const MyEffectsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.effectJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MyEffectsCompanion.insert({
    required String id,
    required String name,
    required String effectJson,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       effectJson = Value(effectJson),
       createdAt = Value(createdAt);
  static Insertable<MyEffectRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? effectJson,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (effectJson != null) 'effect_json': effectJson,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MyEffectsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? effectJson,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return MyEffectsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      effectJson: effectJson ?? this.effectJson,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (effectJson.present) {
      map['effect_json'] = Variable<String>(effectJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MyEffectsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('effectJson: $effectJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ProjectsTable projects = $ProjectsTable(this);
  late final $AiJobsTable aiJobs = $AiJobsTable(this);
  late final $AiJobImagesTable aiJobImages = $AiJobImagesTable(this);
  late final $TemplateMarksTable templateMarks = $TemplateMarksTable(this);
  late final $PresetsTable presets = $PresetsTable(this);
  late final $MyEffectsTable myEffects = $MyEffectsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    projects,
    aiJobs,
    aiJobImages,
    templateMarks,
    presets,
    myEffects,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'ai_jobs',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('ai_job_images', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ProjectsTableCreateCompanionBuilder = ProjectsCompanion Function({
  required String id,
  Value<String?> name,
  required String sourcePath,
  required String stackJson,
  required int createdAt,
  required int updatedAt,
  Value<String?> exportedHash,
  Value<String?> exportedKey,
  Value<int?> deletedAt,
  Value<int> rowid,
});
typedef $$ProjectsTableUpdateCompanionBuilder = ProjectsCompanion Function({
  Value<String> id,
  Value<String?> name,
  Value<String> sourcePath,
  Value<String> stackJson,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<String?> exportedHash,
  Value<String?> exportedKey,
  Value<int?> deletedAt,
  Value<int> rowid,
});

class $$ProjectsTableFilterComposer
    extends Composer<_$AppDatabase, $ProjectsTable> {
  $$ProjectsTableFilterComposer({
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stackJson => $composableBuilder(
    column: $table.stackJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exportedHash => $composableBuilder(
    column: $table.exportedHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exportedKey => $composableBuilder(
    column: $table.exportedKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProjectsTableOrderingComposer
    extends Composer<_$AppDatabase, $ProjectsTable> {
  $$ProjectsTableOrderingComposer({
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stackJson => $composableBuilder(
    column: $table.stackJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exportedHash => $composableBuilder(
    column: $table.exportedHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exportedKey => $composableBuilder(
    column: $table.exportedKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProjectsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProjectsTable> {
  $$ProjectsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get stackJson =>
      $composableBuilder(column: $table.stackJson, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get exportedHash => $composableBuilder(
    column: $table.exportedHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get exportedKey => $composableBuilder(
    column: $table.exportedKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$ProjectsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProjectsTable,
          ProjectRow,
          $$ProjectsTableFilterComposer,
          $$ProjectsTableOrderingComposer,
          $$ProjectsTableAnnotationComposer,
          $$ProjectsTableCreateCompanionBuilder,
          $$ProjectsTableUpdateCompanionBuilder,
          (
            ProjectRow,
            BaseReferences<_$AppDatabase, $ProjectsTable, ProjectRow>,
          ),
          ProjectRow,
          PrefetchHooks Function()
        > {
  $$ProjectsTableTableManager(_$AppDatabase db, $ProjectsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProjectsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProjectsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProjectsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<String> sourcePath = const Value.absent(),
                Value<String> stackJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<String?> exportedHash = const Value.absent(),
                Value<String?> exportedKey = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProjectsCompanion(
                id: id,
                name: name,
                sourcePath: sourcePath,
                stackJson: stackJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                exportedHash: exportedHash,
                exportedKey: exportedKey,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> name = const Value.absent(),
                required String sourcePath,
                required String stackJson,
                required int createdAt,
                required int updatedAt,
                Value<String?> exportedHash = const Value.absent(),
                Value<String?> exportedKey = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProjectsCompanion.insert(
                id: id,
                name: name,
                sourcePath: sourcePath,
                stackJson: stackJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                exportedHash: exportedHash,
                exportedKey: exportedKey,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProjectsTable, ProjectRow>(table),
                  BaseReferences<_$AppDatabase, $ProjectsTable, ProjectRow>(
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

typedef $$ProjectsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProjectsTable,
      ProjectRow,
      $$ProjectsTableFilterComposer,
      $$ProjectsTableOrderingComposer,
      $$ProjectsTableAnnotationComposer,
      $$ProjectsTableCreateCompanionBuilder,
      $$ProjectsTableUpdateCompanionBuilder,
      (ProjectRow, BaseReferences<_$AppDatabase, $ProjectsTable, ProjectRow>),
      ProjectRow,
      PrefetchHooks Function()
    >;
typedef $$AiJobsTableCreateCompanionBuilder = AiJobsCompanion Function({
  required String jobId,
  required String template,
  required int createdAt,
  required String status,
  Value<int> rowid,
});
typedef $$AiJobsTableUpdateCompanionBuilder = AiJobsCompanion Function({
  Value<String> jobId,
  Value<String> template,
  Value<int> createdAt,
  Value<String> status,
  Value<int> rowid,
});

final class $$AiJobsTableReferences
    extends BaseReferences<_$AppDatabase, $AiJobsTable, AiJobRow> {
  $$AiJobsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$AiJobImagesTable, List<AiJobImageRow>>
  _aiJobImagesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.aiJobImages,
    aliasName: 'ai_jobs__job_id__ai_job_images__job_id',
  );

  $$AiJobImagesTableProcessedTableManager get aiJobImagesRefs {
    final manager = $$AiJobImagesTableTableManager(
      $_db,
      $_db.aiJobImages,
    ).filter((f) => f.jobId.jobId.sqlEquals($_itemColumn<String>('job_id')!));

    final cache = $_typedResult.readTableOrNull(_aiJobImagesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$AiJobsTableFilterComposer
    extends Composer<_$AppDatabase, $AiJobsTable> {
  $$AiJobsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get jobId => $composableBuilder(
    column: $table.jobId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get template => $composableBuilder(
    column: $table.template,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> aiJobImagesRefs(
    Expression<bool> Function($$AiJobImagesTableFilterComposer f) f,
  ) {
    final $$AiJobImagesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.jobId,
      referencedTable: $db.aiJobImages,
      getReferencedColumn: (t) => t.jobId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AiJobImagesTableFilterComposer(
            $db: $db,
            $table: $db.aiJobImages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AiJobsTableOrderingComposer
    extends Composer<_$AppDatabase, $AiJobsTable> {
  $$AiJobsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get jobId => $composableBuilder(
    column: $table.jobId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get template => $composableBuilder(
    column: $table.template,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiJobsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AiJobsTable> {
  $$AiJobsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get jobId =>
      $composableBuilder(column: $table.jobId, builder: (column) => column);

  GeneratedColumn<String> get template =>
      $composableBuilder(column: $table.template, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  Expression<T> aiJobImagesRefs<T extends Object>(
    Expression<T> Function($$AiJobImagesTableAnnotationComposer a) f,
  ) {
    final $$AiJobImagesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.jobId,
      referencedTable: $db.aiJobImages,
      getReferencedColumn: (t) => t.jobId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AiJobImagesTableAnnotationComposer(
            $db: $db,
            $table: $db.aiJobImages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AiJobsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AiJobsTable,
          AiJobRow,
          $$AiJobsTableFilterComposer,
          $$AiJobsTableOrderingComposer,
          $$AiJobsTableAnnotationComposer,
          $$AiJobsTableCreateCompanionBuilder,
          $$AiJobsTableUpdateCompanionBuilder,
          (AiJobRow, $$AiJobsTableReferences),
          AiJobRow,
          PrefetchHooks Function({bool aiJobImagesRefs})
        > {
  $$AiJobsTableTableManager(_$AppDatabase db, $AiJobsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiJobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiJobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiJobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> jobId = const Value.absent(),
                Value<String> template = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiJobsCompanion(
                jobId: jobId,
                template: template,
                createdAt: createdAt,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String jobId,
                required String template,
                required int createdAt,
                required String status,
                Value<int> rowid = const Value.absent(),
              }) => AiJobsCompanion.insert(
                jobId: jobId,
                template: template,
                createdAt: createdAt,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiJobsTable, AiJobRow>(table),
                  $$AiJobsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({aiJobImagesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (aiJobImagesRefs) db.aiJobImages],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (aiJobImagesRefs)
                    await $_getPrefetchedDataByColumns<
                      AiJobRow,
                      $AiJobsTable,
                      AiJobImageRow,
                      $AiJobImagesTable
                    >(
                      currentTable: table,
                      referencedTable: $$AiJobsTableReferences
                          ._aiJobImagesRefsTable(db),
                      managerFromTypedResult: (p0) => $$AiJobsTableReferences(
                        db,
                        table,
                        p0,
                      ).aiJobImagesRefs,
                      currentColumn: 'job_id',
                      referencedColumn: 'job_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$AiJobsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AiJobsTable,
      AiJobRow,
      $$AiJobsTableFilterComposer,
      $$AiJobsTableOrderingComposer,
      $$AiJobsTableAnnotationComposer,
      $$AiJobsTableCreateCompanionBuilder,
      $$AiJobsTableUpdateCompanionBuilder,
      (AiJobRow, $$AiJobsTableReferences),
      AiJobRow,
      PrefetchHooks Function({bool aiJobImagesRefs})
    >;
typedef $$AiJobImagesTableCreateCompanionBuilder =
    AiJobImagesCompanion Function({
      required String jobId,
      required int position,
      required String path,
      Value<int> rowid,
    });
typedef $$AiJobImagesTableUpdateCompanionBuilder =
    AiJobImagesCompanion Function({
      Value<String> jobId,
      Value<int> position,
      Value<String> path,
      Value<int> rowid,
    });

final class $$AiJobImagesTableReferences
    extends BaseReferences<_$AppDatabase, $AiJobImagesTable, AiJobImageRow> {
  $$AiJobImagesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $AiJobsTable _jobIdTable(_$AppDatabase db) =>
      db.aiJobs.createAlias('ai_job_images__job_id__ai_jobs__job_id');

  $$AiJobsTableProcessedTableManager get jobId {
    final $_column = $_itemColumn<String>('job_id')!;

    final manager = $$AiJobsTableTableManager(
      $_db,
      $_db.aiJobs,
    ).filter((f) => f.jobId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_jobIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AiJobImagesTableFilterComposer
    extends Composer<_$AppDatabase, $AiJobImagesTable> {
  $$AiJobImagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  $$AiJobsTableFilterComposer get jobId {
    final $$AiJobsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.jobId,
      referencedTable: $db.aiJobs,
      getReferencedColumn: (t) => t.jobId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AiJobsTableFilterComposer(
            $db: $db,
            $table: $db.aiJobs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AiJobImagesTableOrderingComposer
    extends Composer<_$AppDatabase, $AiJobImagesTable> {
  $$AiJobImagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  $$AiJobsTableOrderingComposer get jobId {
    final $$AiJobsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.jobId,
      referencedTable: $db.aiJobs,
      getReferencedColumn: (t) => t.jobId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AiJobsTableOrderingComposer(
            $db: $db,
            $table: $db.aiJobs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AiJobImagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $AiJobImagesTable> {
  $$AiJobImagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  $$AiJobsTableAnnotationComposer get jobId {
    final $$AiJobsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.jobId,
      referencedTable: $db.aiJobs,
      getReferencedColumn: (t) => t.jobId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AiJobsTableAnnotationComposer(
            $db: $db,
            $table: $db.aiJobs,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AiJobImagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AiJobImagesTable,
          AiJobImageRow,
          $$AiJobImagesTableFilterComposer,
          $$AiJobImagesTableOrderingComposer,
          $$AiJobImagesTableAnnotationComposer,
          $$AiJobImagesTableCreateCompanionBuilder,
          $$AiJobImagesTableUpdateCompanionBuilder,
          (AiJobImageRow, $$AiJobImagesTableReferences),
          AiJobImageRow,
          PrefetchHooks Function({bool jobId})
        > {
  $$AiJobImagesTableTableManager(_$AppDatabase db, $AiJobImagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiJobImagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiJobImagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiJobImagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> jobId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiJobImagesCompanion(
                jobId: jobId,
                position: position,
                path: path,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String jobId,
                required int position,
                required String path,
                Value<int> rowid = const Value.absent(),
              }) => AiJobImagesCompanion.insert(
                jobId: jobId,
                position: position,
                path: path,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiJobImagesTable, AiJobImageRow>(table),
                  $$AiJobImagesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({jobId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (jobId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.jobId,
                        referencedTable: $$AiJobImagesTableReferences
                            ._jobIdTable(db),
                        referencedColumn: $$AiJobImagesTableReferences
                            ._jobIdTable(db)
                            .jobId,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AiJobImagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AiJobImagesTable,
      AiJobImageRow,
      $$AiJobImagesTableFilterComposer,
      $$AiJobImagesTableOrderingComposer,
      $$AiJobImagesTableAnnotationComposer,
      $$AiJobImagesTableCreateCompanionBuilder,
      $$AiJobImagesTableUpdateCompanionBuilder,
      (AiJobImageRow, $$AiJobImagesTableReferences),
      AiJobImageRow,
      PrefetchHooks Function({bool jobId})
    >;
typedef $$TemplateMarksTableCreateCompanionBuilder =
    TemplateMarksCompanion Function({
      required String key,
      Value<int?> favoriteAt,
      Value<int?> usedAt,
      Value<int> rowid,
    });
typedef $$TemplateMarksTableUpdateCompanionBuilder =
    TemplateMarksCompanion Function({
      Value<String> key,
      Value<int?> favoriteAt,
      Value<int?> usedAt,
      Value<int> rowid,
    });

class $$TemplateMarksTableFilterComposer
    extends Composer<_$AppDatabase, $TemplateMarksTable> {
  $$TemplateMarksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get favoriteAt => $composableBuilder(
    column: $table.favoriteAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get usedAt => $composableBuilder(
    column: $table.usedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TemplateMarksTableOrderingComposer
    extends Composer<_$AppDatabase, $TemplateMarksTable> {
  $$TemplateMarksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get favoriteAt => $composableBuilder(
    column: $table.favoriteAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get usedAt => $composableBuilder(
    column: $table.usedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TemplateMarksTableAnnotationComposer
    extends Composer<_$AppDatabase, $TemplateMarksTable> {
  $$TemplateMarksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<int> get favoriteAt => $composableBuilder(
    column: $table.favoriteAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get usedAt =>
      $composableBuilder(column: $table.usedAt, builder: (column) => column);
}

class $$TemplateMarksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TemplateMarksTable,
          TemplateMarkRow,
          $$TemplateMarksTableFilterComposer,
          $$TemplateMarksTableOrderingComposer,
          $$TemplateMarksTableAnnotationComposer,
          $$TemplateMarksTableCreateCompanionBuilder,
          $$TemplateMarksTableUpdateCompanionBuilder,
          (
            TemplateMarkRow,
            BaseReferences<_$AppDatabase, $TemplateMarksTable, TemplateMarkRow>,
          ),
          TemplateMarkRow,
          PrefetchHooks Function()
        > {
  $$TemplateMarksTableTableManager(_$AppDatabase db, $TemplateMarksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TemplateMarksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TemplateMarksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TemplateMarksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<int?> favoriteAt = const Value.absent(),
                Value<int?> usedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TemplateMarksCompanion(
                key: key,
                favoriteAt: favoriteAt,
                usedAt: usedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                Value<int?> favoriteAt = const Value.absent(),
                Value<int?> usedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TemplateMarksCompanion.insert(
                key: key,
                favoriteAt: favoriteAt,
                usedAt: usedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TemplateMarksTable, TemplateMarkRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $TemplateMarksTable,
                    TemplateMarkRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TemplateMarksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TemplateMarksTable,
      TemplateMarkRow,
      $$TemplateMarksTableFilterComposer,
      $$TemplateMarksTableOrderingComposer,
      $$TemplateMarksTableAnnotationComposer,
      $$TemplateMarksTableCreateCompanionBuilder,
      $$TemplateMarksTableUpdateCompanionBuilder,
      (
        TemplateMarkRow,
        BaseReferences<_$AppDatabase, $TemplateMarksTable, TemplateMarkRow>,
      ),
      TemplateMarkRow,
      PrefetchHooks Function()
    >;
typedef $$PresetsTableCreateCompanionBuilder = PresetsCompanion Function({
  required String id,
  required String name,
  required String presetJson,
  required int createdAt,
  Value<int> rowid,
});
typedef $$PresetsTableUpdateCompanionBuilder = PresetsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> presetJson,
  Value<int> createdAt,
  Value<int> rowid,
});

class $$PresetsTableFilterComposer
    extends Composer<_$AppDatabase, $PresetsTable> {
  $$PresetsTableFilterComposer({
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get presetJson => $composableBuilder(
    column: $table.presetJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PresetsTableOrderingComposer
    extends Composer<_$AppDatabase, $PresetsTable> {
  $$PresetsTableOrderingComposer({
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get presetJson => $composableBuilder(
    column: $table.presetJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PresetsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PresetsTable> {
  $$PresetsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get presetJson => $composableBuilder(
    column: $table.presetJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$PresetsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PresetsTable,
          PresetRow,
          $$PresetsTableFilterComposer,
          $$PresetsTableOrderingComposer,
          $$PresetsTableAnnotationComposer,
          $$PresetsTableCreateCompanionBuilder,
          $$PresetsTableUpdateCompanionBuilder,
          (PresetRow, BaseReferences<_$AppDatabase, $PresetsTable, PresetRow>),
          PresetRow,
          PrefetchHooks Function()
        > {
  $$PresetsTableTableManager(_$AppDatabase db, $PresetsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PresetsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PresetsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PresetsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> presetJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PresetsCompanion(
                id: id,
                name: name,
                presetJson: presetJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String presetJson,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => PresetsCompanion.insert(
                id: id,
                name: name,
                presetJson: presetJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PresetsTable, PresetRow>(table),
                  BaseReferences<_$AppDatabase, $PresetsTable, PresetRow>(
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

typedef $$PresetsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PresetsTable,
      PresetRow,
      $$PresetsTableFilterComposer,
      $$PresetsTableOrderingComposer,
      $$PresetsTableAnnotationComposer,
      $$PresetsTableCreateCompanionBuilder,
      $$PresetsTableUpdateCompanionBuilder,
      (PresetRow, BaseReferences<_$AppDatabase, $PresetsTable, PresetRow>),
      PresetRow,
      PrefetchHooks Function()
    >;
typedef $$MyEffectsTableCreateCompanionBuilder = MyEffectsCompanion Function({
  required String id,
  required String name,
  required String effectJson,
  required int createdAt,
  Value<int> rowid,
});
typedef $$MyEffectsTableUpdateCompanionBuilder = MyEffectsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> effectJson,
  Value<int> createdAt,
  Value<int> rowid,
});

class $$MyEffectsTableFilterComposer
    extends Composer<_$AppDatabase, $MyEffectsTable> {
  $$MyEffectsTableFilterComposer({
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get effectJson => $composableBuilder(
    column: $table.effectJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MyEffectsTableOrderingComposer
    extends Composer<_$AppDatabase, $MyEffectsTable> {
  $$MyEffectsTableOrderingComposer({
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get effectJson => $composableBuilder(
    column: $table.effectJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MyEffectsTableAnnotationComposer
    extends Composer<_$AppDatabase, $MyEffectsTable> {
  $$MyEffectsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get effectJson => $composableBuilder(
    column: $table.effectJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MyEffectsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MyEffectsTable,
          MyEffectRow,
          $$MyEffectsTableFilterComposer,
          $$MyEffectsTableOrderingComposer,
          $$MyEffectsTableAnnotationComposer,
          $$MyEffectsTableCreateCompanionBuilder,
          $$MyEffectsTableUpdateCompanionBuilder,
          (
            MyEffectRow,
            BaseReferences<_$AppDatabase, $MyEffectsTable, MyEffectRow>,
          ),
          MyEffectRow,
          PrefetchHooks Function()
        > {
  $$MyEffectsTableTableManager(_$AppDatabase db, $MyEffectsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MyEffectsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MyEffectsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MyEffectsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> effectJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MyEffectsCompanion(
                id: id,
                name: name,
                effectJson: effectJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String effectJson,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MyEffectsCompanion.insert(
                id: id,
                name: name,
                effectJson: effectJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MyEffectsTable, MyEffectRow>(table),
                  BaseReferences<_$AppDatabase, $MyEffectsTable, MyEffectRow>(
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

typedef $$MyEffectsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MyEffectsTable,
      MyEffectRow,
      $$MyEffectsTableFilterComposer,
      $$MyEffectsTableOrderingComposer,
      $$MyEffectsTableAnnotationComposer,
      $$MyEffectsTableCreateCompanionBuilder,
      $$MyEffectsTableUpdateCompanionBuilder,
      (
        MyEffectRow,
        BaseReferences<_$AppDatabase, $MyEffectsTable, MyEffectRow>,
      ),
      MyEffectRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ProjectsTableTableManager get projects =>
      $$ProjectsTableTableManager(_db, _db.projects);
  $$AiJobsTableTableManager get aiJobs =>
      $$AiJobsTableTableManager(_db, _db.aiJobs);
  $$AiJobImagesTableTableManager get aiJobImages =>
      $$AiJobImagesTableTableManager(_db, _db.aiJobImages);
  $$TemplateMarksTableTableManager get templateMarks =>
      $$TemplateMarksTableTableManager(_db, _db.templateMarks);
  $$PresetsTableTableManager get presets =>
      $$PresetsTableTableManager(_db, _db.presets);
  $$MyEffectsTableTableManager get myEffects =>
      $$MyEffectsTableTableManager(_db, _db.myEffects);
}
