import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/presets/preset_store.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:drift/native.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

/// 내 보정 (ADR 0040): 저장해 두고 다음 사진에 한 번에.
void main() {
  final t = DateTime(2026, 12, 25);
  final left = testFace(cx: 0.28, size: 0.7);
  final right = testFace(cx: 0.72, size: 0.7);
  const args = EditorArgs(projectId: 'p1');
  Finder key(String k) => find.byKey(ValueKey(k));

  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('preset');
    final photo = img.Image(width: 64, height: 64);
    img.fill(photo, color: img.ColorRgb8(205, 170, 150));
    File('${dir.path}/p1.png').writeAsBytesSync(img.encodePng(photo));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Project project({EditStack? stack}) => Project(
    id: 'p1',
    sourcePath: '${dir.path}/p1.png',
    stack: stack ?? EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );

  EditOp op(String type, Map<String, Object?> params, {int? face}) => EditOp(
    id: '$type$face',
    type: type,
    params: params,
    target: face == null ? OpTarget.none : OpTarget(faceId: face),
    createdAt: t,
  );

  Future<(TestApp, EditorController)> open(
    WidgetTester tester, {
    int people = 1,
    List<EditOp> ops = const [],
    List<BeautyPreset> presets = const [],
  }) async {
    final app = TestApp(
      fullEngine: false,
      faceLocator: _Faces([left, right].take(people).toList()),
      projects: [project(stack: EditStack(ops: ops))],
    );
    for (final (i, p) in presets.indexed) {
      await PresetStore(app.db).add(p, at: t.add(Duration(minutes: i)));
    }
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    for (var i = 0; i < 60; i++) {
      if (app.container.read(editorControllerProvider(args)).faces != null) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return (app, app.container.read(editorControllerProvider(args).notifier));
  }

  EditorState st(TestApp app) => app.container.read(editorControllerProvider(args));
  Future<List<BeautyPreset>> saved(TestApp app) => PresetStore(app.db).list();

  final soft = BeautyPreset(
    id: 'soft',
    name: '셀카용',
    values: const {
      'skin.smooth': {'amount': 40, 'texture': 35},
      'face.midface.length': {'amount': -20},
      'filter.lut': {'filter': 'film_gray', 'amount': 60},
    },
  );
  final bright = BeautyPreset(
    id: 'bright',
    name: '밝게',
    values: const {
      'skin.tone': {'warmth': 0, 'brightness': 20},
    },
  );

  group('저장', () {
    testWidgets('보정한 게 없으면 줄이 없고, 보정하면 저장 버튼이 뜬다', (tester) async {
      final (_, c) = await open(tester);
      expect(key('preset.bar'), findsNothing);
      c
        ..openTool(ToolRegistry.builtIn['skin.smooth']!)
        ..setParam('amount', 50);
      await c.applyTool();
      await tester.pumpAndSettle();
      expect(key('preset.save'), findsOneWidget);
    });

    testWidgets('이름을 적고 저장하면 칩이 생기고, 필터·색을 빼고 저장할 수 있다', (tester) async {
      final (app, _) = await open(
        tester,
        ops: [
          op('skin.smooth', {'amount': 50}),
          op('filter.lut', {'filter': 'film_gray', 'amount': 60}),
        ],
      );
      await tester.tap(key('preset.save'));
      await tester.pumpAndSettle();
      await tester.enterText(key('preset.name'), '  내 셀카  ');
      await tester.tap(key('preset.withColor'));
      await tester.pumpAndSettle();
      await tester.tap(key('preset.save.done'));
      await tester.pumpAndSettle();
      final p = (await saved(app)).single;
      expect(p.name, '내 셀카');
      expect(p.values.keys, ['skin.smooth']);
      expect(find.text('내 셀카'), findsOneWidget);
      expect(find.text(en.presetSavedToast), findsOneWidget);
    });

    testWidgets('이름을 지우고 저장하면 안 겹치는 기본 이름이 붙는다', (tester) async {
      final (app, _) = await open(
        tester,
        ops: [
          op('skin.smooth', {'amount': 50}),
        ],
        presets: [BeautyPreset(id: 'x', name: en.presetDefaultName(1), values: bright.values)],
      );
      await tester.tap(key('preset.save'));
      await tester.pumpAndSettle();
      expect(key('preset.withColor'), findsNothing, reason: '얼굴 보정뿐이면 물을 게 없다');
      await tester.enterText(key('preset.name'), '');
      await tester.tap(key('preset.save.done'));
      await tester.pumpAndSettle();
      expect((await saved(app)).map((p) => p.name), contains(en.presetDefaultName(2)));
    });

    testWidgets('여러 명 사진에서 한 사람만 고쳤으면 그 사람 값을 담는다', (tester) async {
      final (app, _) = await open(
        tester,
        people: 2,
        ops: [
          op('skin.smooth', {'amount': 20}),
          op('skin.smooth', {'amount': 70}, face: faceIdOf(right)),
          op('face.nose.size', {'amount': -15}, face: faceIdOf(right)),
        ],
      );
      await tester.tap(key('preset.save'));
      await tester.pumpAndSettle();
      expect(find.text(en.presetWhoSave), findsOneWidget);
      await tester.ensureVisible(key('preset.save.done'));
      await tester.tap(key('preset.save.done'));
      await tester.pumpAndSettle();
      final p = (await saved(app)).single;
      expect(p.values['skin.smooth']!['amount'], 70);
      expect(p.values.keys, contains('face.nose.size'));
    });
  });

  group('입히기', () {
    testWidgets('한 번 누르면 입고, 다시 누르면 벗고, 다른 걸 누르면 바꿔 입는다', (tester) async {
      final (app, c) = await open(
        tester,
        ops: [
          op('adjust.basic', {'brightness': 5}),
        ],
        presets: [soft, bright],
      );
      final spot = tester.getCenter(key('preset.soft'));
      await tester.tap(key('preset.soft'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(key('preset.soft')), spot, reason: '입어도 칩 자리가 안 밀린다');
      expect(st(app).stack.active.map((o) => o.type), [
        'adjust.basic',
        'skin.smooth',
        'face.midface.length',
        'filter.lut',
      ]);
      expect(c.wornPreset, 'soft');
      await tester.tap(key('preset.save'));
      await tester.pumpAndSettle();
      expect(key('preset.name'), findsNothing, reason: '방금 입은 걸 또 저장하게 하지 않는다');

      await tester.tap(key('preset.bright'));
      await tester.pumpAndSettle();
      expect(st(app).stack.active.map((o) => o.type), ['adjust.basic', 'skin.tone']);

      await tester.tap(key('preset.bright'));
      await tester.pumpAndSettle();
      expect(st(app).stack.active.map((o) => o.type), ['adjust.basic'], reason: '내가 하던 보정은 남는다');
      expect((await app.repo.find('p1'))!.stack.active, hasLength(1), reason: '작업에도 저장된다');
    });

    testWidgets('여러 명 사진이면 누구에게 입힐지 묻고, 고른 사람에게만 건다', (tester) async {
      final (app, _) = await open(tester, people: 2, presets: [soft]);
      await tester.tap(key('preset.soft'));
      await tester.pumpAndSettle();
      expect(key('preset.who'), findsOneWidget);
      expect(st(app).stack.active, isEmpty, reason: '고르기 전엔 아무에게도 안 건다');
      await tester.tap(key('editor.face.1'));
      await tester.pumpAndSettle();
      final ops = st(app).stack.active;
      for (final o in ops.where((o) => isPerFaceTool(o.type))) {
        expect(o.target.faceId, faceIdOf(right), reason: o.type);
      }
      expect(ops.last.target, OpTarget.none, reason: '필터는 사진 전체');
    });

    testWidgets('묻는 창을 그냥 닫으면 아무 일도 없다', (tester) async {
      final (app, _) = await open(tester, people: 2, presets: [soft]);
      await tester.tap(key('preset.soft'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(st(app).stack.active, isEmpty);
    });

    testWidgets('얼굴이 없는 사진: 필터만 걸고, 얼굴 보정뿐이면 말해 준다', (tester) async {
      final (app, _) = await open(tester, people: 0, presets: [soft, bright]);
      await tester.tap(key('preset.soft'));
      await tester.pumpAndSettle();
      expect(st(app).stack.active.map((o) => o.type), ['filter.lut']);
      await tester.tap(key('preset.soft'));
      await tester.pumpAndSettle();
      await tester.tap(key('preset.bright'));
      await tester.pump();
      await tester.pump();
      expect(st(app).stack.active, isEmpty);
      expect(find.text(en.editorNoFaceToast), findsOneWidget);
    });
  });

  group('목록', () {
    testWidgets('지워도 되돌릴 수 있고, 자리와 값이 그대로다', (tester) async {
      final (app, _) = await open(tester, presets: [soft, bright]);
      await tester.ensureVisible(key('preset.manage'));
      await tester.pumpAndSettle();
      await tester.tap(key('preset.manage'));
      await tester.pumpAndSettle();
      await tester.tap(key('preset.delete.soft'));
      await tester.pumpAndSettle();
      expect((await saved(app)).map((p) => p.id), ['bright']);
      await tester.tap(find.text(en.editorUndo));
      await tester.pumpAndSettle();
      final back = await saved(app);
      expect(back.map((p) => p.id), ['bright', 'soft']);
      expect(back.last.values, soft.values);
      expect(key('preset.soft'), findsOneWidget);
    });

    testWidgets('이름을 바꾼다 (빈 이름은 무시)', (tester) async {
      final (app, _) = await open(tester, presets: [soft]);
      await tester.longPress(key('preset.soft'));
      await tester.pumpAndSettle();
      await tester.tap(key('preset.rename.soft'));
      await tester.pumpAndSettle();
      await tester.enterText(key('preset.rename.field'), '   ');
      await tester.tap(find.text(en.commonDone));
      await tester.pumpAndSettle();
      expect((await saved(app)).single.name, '셀카용');
      await tester.tap(key('preset.rename.soft'));
      await tester.pumpAndSettle();
      await tester.enterText(key('preset.rename.field'), '회색');
      await tester.tap(find.text(en.commonDone));
      await tester.pumpAndSettle();
      expect((await saved(app)).single.name, '회색');
    });

    test('못 읽는 줄이 있어도 나머지는 보이고, 줄은 지워지지 않는다', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = PresetStore(db);
      await store.add(soft, at: t);
      await db
          .into(db.presets)
          .insert(PresetsCompanion.insert(id: 'bad', name: '?', presetJson: '{', createdAt: 1));
      expect((await store.list()).map((p) => p.id), ['soft']);
      expect(await db.select(db.presets).get(), hasLength(2));
    });

    test('옛 앱 DB(1판)를 열면 작업은 그대로 두고 내 보정 표만 새로 생긴다', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) => raw
            ..execute(
              'CREATE TABLE projects (id TEXT NOT NULL PRIMARY KEY, name TEXT, source_path TEXT NOT NULL, '
              'stack_json TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
              'exported_hash TEXT, exported_key TEXT, deleted_at INTEGER)',
            )
            ..execute(
              'INSERT INTO projects (id, source_path, stack_json, created_at, updated_at) VALUES (?, ?, ?, 1, 1)',
              ['old', '/a.jpg', jsonEncode(EditStack.empty.toJson())],
            )
            ..execute('PRAGMA user_version = 1'),
        ),
      );
      addTearDown(db.close);
      expect((await db.select(db.projects).get()).single.id, 'old');
      await PresetStore(db).add(soft, at: t);
      expect(await PresetStore(db).list(), hasLength(1));
    });
  });
}
