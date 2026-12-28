import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/auto_tone_sampler.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/horizon_finder.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 사진 보고 제안 (EDIT_PLUS_PLAN.md 3장): 편집기를 처음 열면 아이콘 줄 위에 고칠 만한 것 0~3개.
void main() {
  final t = DateTime(2026, 12, 28);
  const args = EditorArgs(projectId: 'p1', category: ToolCategory.adjust);
  const dark = {'exposure': 20, 'contrast': 6, 'highlights': 0, 'shadows': 4, 'temperature': 0};
  const hazy = PhotoLook(scene: 0.55, black: 0.3, white: 0.75);
  const plain = PhotoLook(scene: 0.5, black: 0.02, white: 0.97);

  Future<(TestApp, EditorController)> open(
    WidgetTester tester, {
    Map<String, int>? tone,
    PhotoLook look = plain,
    double? tilt,
    EditStack? stack,
    String source = '/fake/p1.jpg',
    List<FaceGeometry> faces = const [],
    bool person = false,
  }) async {
    final app = TestApp(
      faceLocator: _Faces(faces),
      projects: [
        Project(
          id: 'p1',
          sourcePath: source,
          stack: stack ?? EditStack.empty,
          createdAt: t,
          updatedAt: t,
        ),
      ],
      fullEngine: false,
      extraOverrides: [
        autoToneProvider.overrideWithValue(_Sampler(tone, look)),
        horizonFinderProvider.overrideWithValue(_Horizon(tilt)),
        personSegmenterProvider.overrideWithValue(_Person(whole: person)),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.adjust),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (app, app.container.read(editorControllerProvider(args).notifier));
  }

  Finder chip(Suggestion s) => find.byKey(ValueKey('suggest.${s.name}'));

  testWidgets('어두운 사진엔 [밝게] — 누르면 자동 보정 한 줄, 다시 누르면 그 한 줄만 빠진다', (tester) async {
    final (app, c) = await open(tester, tone: dark);
    expect(c.suggestionChips, [Suggestion.brighten]);
    expect(chip(Suggestion.brighten), findsOneWidget);
    await tester.tap(chip(Suggestion.brighten));
    await tester.pump();
    final ops = c.state.stack.active;
    expect(ops, hasLength(1));
    expect(ops.single.type, 'adjust.basic');
    expect(ops.single.params['exposure'], 20);
    expect(c.suggestedOn, [Suggestion.brighten]);
    expect(chip(Suggestion.brighten), findsOneWidget, reason: '누른 칩은 남는다');
    await tester.tap(chip(Suggestion.brighten));
    await tester.pump();
    expect(c.state.stack.active, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('밝게와 안개 걷기는 같은 조정 칸이라 겹쳐 남고, 하나를 빼도 다른 하나는 그대로', (tester) async {
    final (_, c) = await open(tester, tone: dark, look: hazy);
    expect(c.suggestionChips, [Suggestion.brighten, Suggestion.dehaze]);
    await c.toggleSuggestion(Suggestion.brighten);
    await c.toggleSuggestion(Suggestion.dehaze);
    final last = c.state.stack.active.last.params;
    expect(last['exposure'], 20, reason: '밝게가 남아 있다');
    expect(last['dehaze'], greaterThan(0));
    await c.toggleSuggestion(Suggestion.brighten);
    final only = c.state.stack.active;
    expect(only, hasLength(1));
    expect(only.single.params['exposure'], 0, reason: '밝게만 빠진다');
    expect(only.single.params['dehaze'], greaterThan(0));
  });

  testWidgets('기운 사진엔 [수평 맞추기] — 자동 수평과 같은 쪽으로 돌린다', (tester) async {
    final (_, c) = await open(tester, tilt: 3);
    expect(c.suggestionChips, [Suggestion.level]);
    await c.toggleSuggestion(Suggestion.level);
    final op = c.state.stack.active.single;
    expect(op.type, rotateTool);
    expect(splitAngle(op.params['angle']! as num).tilt, closeTo(-3, 1e-9));
  });

  testWidgets('다른 도구를 하나라도 쓰면 칩 줄이 사라진다', (tester) async {
    final (_, c) = await open(tester, tone: dark);
    expect(c.showSuggestions, isTrue);
    c.openTool(ToolRegistry.builtIn['effect.vignette']!);
    await tester.pump();
    expect(c.showSuggestions, isFalse, reason: '도구를 연 동안');
    c.setParam('amount', 20);
    await c.applyTool();
    // 판이 바뀌는 그림(AnimatedSwitcher)이 끝날 때까지.
    await tester.pump(const Duration(seconds: 1));
    expect(c.showSuggestions, isFalse);
    expect(chip(Suggestion.brighten), findsNothing);
  });

  testWidgets('이미 고친 작업을 다시 열면 칩을 안 띄운다', (tester) async {
    final edited = EditStack.empty.apply(
      EditOp(id: 'o1', type: 'effect.vignette', params: const {'amount': 10}, createdAt: t),
    );
    final (_, c) = await open(tester, tone: dark, stack: edited);
    expect(c.showSuggestions, isFalse);
    expect(chip(Suggestion.brighten), findsNothing);
  });

  group('역광 얼굴', () {
    late Directory dir;
    late String photo;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('suggest');
      photo = '${dir.path}/p.png';
      File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 64, height: 64)));
    });
    tearDown(() => dir.deleteSync(recursive: true));
    const backlit = PhotoLook(scene: 0.5, black: 0.05, white: 0.98, face: 0.3, backdrop: 0.9);

    testWidgets('사람 지도가 있으면 [얼굴 밝게] = 부분 보정의 사람 밝기 한 줄', (tester) async {
      final (_, c) = await open(
        tester,
        tone: dark,
        look: backlit,
        source: photo,
        faces: [testFace()],
        person: true,
      );
      for (var i = 0; i < 40 && c.state.person == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(c.state.person, isNotNull);
      expect(c.suggestionChips, contains(Suggestion.faceLight));
      expect(c.suggestionChips, isNot(contains(Suggestion.brighten)), reason: '바탕이 날아간다');
      await c.toggleSuggestion(Suggestion.faceLight);
      final op = c.state.stack.active.single;
      expect(op.type, regionTool);
      expect(op.params['personBrightness'], greaterThan(0));
      expect(op.params['backgroundBrightness'], 0, reason: '바탕은 그대로');
    });

    testWidgets('사람 지도가 없으면 그 자리에 [밝게]', (tester) async {
      final (_, c) = await open(
        tester,
        tone: dark,
        look: backlit,
        source: photo,
        faces: [testFace()],
      );
      expect(c.suggestionChips.first, Suggestion.brighten);
      expect(c.suggestionChips, isNot(contains(Suggestion.faceLight)));
    });
  });

  testWidgets('괜찮은 사진엔 칩이 없다', (tester) async {
    final (_, c) = await open(tester, tone: const {'exposure': 0}, tilt: 0.2);
    expect(c.suggestionChips, isEmpty);
    expect(find.byKey(const ValueKey('preset.bar')), findsNothing);
  });
}

class _Sampler extends AutoToneSampler {
  new(this.tone, this.photo) : super(FaceStore(const NoFaceLocator()));

  final Map<String, int>? tone;
  final PhotoLook photo;

  @override
  Future<Map<String, int>?> analyze(String path) async => tone;

  @override
  Future<PhotoLook?> look(String path) async => photo;
}

class _Horizon extends HorizonFinder {
  new(this.tilt);

  final double? tilt;

  @override
  Future<double?> tiltOf(String path, {Bend bend = Bend.none}) async => tilt;
}

class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

/// 사진 아래쪽 3/4 이 사람 (다 덮으면 사람 없는 것으로 본다).
class _Person implements PersonSegmenter {
  const new({required this.whole});

  final bool whole;

  @override
  Future<PersonMask?> segment(ui.Image image) async =>
      whole ? PersonMask(8, 8, Uint8List(64)..fillRange(16, 64, 255)) : null;
}
