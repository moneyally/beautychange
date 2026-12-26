import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// 앱 안 DB (ADR 0028). 기기에서 자라는 목록의 원본: 편집 프로젝트, AI 보관함, 템플릿 별·최근.
/// 작은 설정 값은 SharedPreferences, 서버 출입증은 보안 저장소, 사진 자체는 앱 폴더 파일이다.
/// 시각은 모두 UTC 밀리초 정수 (drift 기본 DateTime 은 초 단위라 정렬이 겹친다).

/// 편집 프로젝트 (설계서 14.1). 픽셀 결과는 저장하지 않는다 — 원본 경로 + 편집 기록.
@DataClassName('ProjectRow')
class Projects extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().nullable()();
  TextColumn get sourcePath => text()();

  /// EditStack JSON (자기 schemaVersion 을 들고 있다).
  TextColumn get stackJson => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  TextColumn get exportedHash => text().nullable()();
  TextColumn get exportedKey => text().nullable()();

  /// 휴지통에 넣은 시각. null = 살아 있음.
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// AI 만들기 한 번 (앱 안 보관함).
@DataClassName('AiJobRow')
class AiJobs extends Table {
  TextColumn get jobId => text()();
  TextColumn get template => text()();
  IntColumn get createdAt => integer()();

  /// pending | done | failed | blocked | expired | missing
  TextColumn get status => text()();

  @override
  Set<Column<Object>> get primaryKey => {jobId};
}

/// AI 결과 사진 (앱 폴더 파일 경로). 작업을 지우면 같이 지워진다.
@DataClassName('AiJobImageRow')
class AiJobImages extends Table {
  TextColumn get jobId => text().references(AiJobs, #jobId, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get path => text()();

  @override
  Set<Column<Object>> get primaryKey => {jobId, position};
}

/// 템플릿 탭 별(AI 템플릿)과 최근 쓴 것. 열쇠 = `ai:<id>` / `f:<id>`.
@DataClassName('TemplateMarkRow')
class TemplateMarks extends Table {
  TextColumn get key => text()();
  IntColumn get favoriteAt => integer().nullable()();
  IntColumn get usedAt => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// 내 보정 (ADR 0040): 저장해 두고 다음 사진에 한 번에 입히는 보정값 묶음. 사진·얼굴 정보는 없다.
@DataClassName('PresetRow')
class Presets extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// BeautyPreset JSON (자기 버전 `v` 를 들고 있다).
  TextColumn get presetJson => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 내 효과 (ADR 0059): 카메라 띠 왼쪽에 동그라미로 뜨는, 저장해 둔 한 벌. 사진·얼굴 정보는 없다.
@DataClassName('MyEffectRow')
class MyEffects extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// SavedLook JSON (자기 버전 `v` 를 들고 있다).
  TextColumn get effectJson => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [Projects, AiJobs, AiJobImages, TemplateMarks, Presets, MyEffects])
class AppDatabase extends _$AppDatabase {
  new(super.e);

  /// 앱 지원 폴더(사용자에게 안 보이는 곳)의 [fileName].
  factory open() => AppDatabase(
    driftDatabase(
      name: _name,
      native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
    ),
  );

  /// DB 파일 이름 (drift_flutter 가 [_name] 뒤에 .sqlite 를 붙인다).
  static const fileName = '$_name.sqlite';
  static const _name = 'beautychange';

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // 2: 내 보정 표. 옛 표는 그대로 둔다 (쓰던 작업이 사라지지 않게).
      if (from < 2) await m.createTable(presets);
      // 3: 내 효과 표.
      if (from < 3) await m.createTable(myEffects);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

/// 앱 전역 DB. bootstrap 이 열어서 넣고, 시험은 메모리 DB 를 넣는다.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('bootstrap 에서 AppDatabase 를 override 해야 해요'),
);
