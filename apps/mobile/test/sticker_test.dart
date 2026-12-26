import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/sticker_name.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/sticker/cutout.dart';
import 'package:beautychange/features/sticker/my_stickers.dart';
import 'package:beautychange/features/sticker/sticker_page.dart';
import 'package:beautychange/features/sticker/subject_segmenter.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 끝나지 않는 사람 가르기 (아주 느린 폰).
class _Stuck implements PersonSegmenter {
  @override
  Future<PersonMask?> segment(ui.Image upright) => Completer<PersonMask?>().future;
}

/// 내 사진 스티커 (ADR 0055).
const (int, int) _photoSize = (160, 200);

/// 파란 벽 앞의 빨간 동그라미들 (가로, 세로, 반지름).
Uint8List _scene(List<(double, double, double)> dots) {
  final (w, h) = _photoSize;
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final a = _cover(dots, x + 0.5, y + 0.5);
      final i = (y * w + x) * 4;
      px[i] = (220 * a + 30 * (1 - a)).round();
      px[i + 1] = (40 * a + 60 * (1 - a)).round();
      px[i + 2] = (40 * a + 220 * (1 - a)).round();
      px[i + 3] = 255;
    }
  }
  return px;
}

double _cover(List<(double, double, double)> dots, double x, double y) => dots
    .map(
      (d) =>
          (d.$3 - math.sqrt(math.pow(x - d.$1, 2) + math.pow(y - d.$2, 2)) + 0.5).clamp(0.0, 1.0),
    )
    .fold(0, math.max);

PersonMask _mask(List<(double, double, double)> dots) {
  final (w, h) = _photoSize;
  const n = 64;
  return PersonMask(
    n,
    n,
    Uint8List.fromList([
      for (var y = 0; y < n; y++)
        for (var x = 0; x < n; x++)
          (_cover(dots, (x + 0.5) * w / n, (y + 0.5) * h / n) * 255).round(),
    ]),
  );
}

class _Segmenter implements PersonSegmenter {
  const new(this.mask);

  final PersonMask? mask;

  @override
  Future<PersonMask?> segment(ui.Image upright) async => mask;
}

class _Finder implements SubjectFinder {
  const new(this.map);

  final SubjectMap? map;

  @override
  Future<SubjectMap?> find(String path) async => File(path).existsSync() ? map : null;
}

void main() {
  const big = (80.0, 90.0, 45.0);

  int alphaAt(Cutout c, int x, int y) => c.rgba[(y * c.width + x) * 4 + 3];
  (int, int, int) colorAt(Cutout c, int x, int y) {
    final i = (y * c.width + x) * 4;
    return (c.rgba[i], c.rgba[i + 1], c.rgba[i + 2]);
  }

  group('오려 내기', () {
    final (w, h) = _photoSize;

    test('고른 것만 남고 둘레가 희고, 바깥은 비어 있다', () {
      final c = cutSticker(_scene([big]), w, h, mask: _mask([big]))!;
      expect(c.width, inInclusiveRange(92, 112));
      final (cx, cy) = (c.width ~/ 2, c.height ~/ 2);
      expect(colorAt(c, cx, cy).$1, greaterThan(200));
      expect(alphaAt(c, 0, 0), 0);
      // 가운데에서 왼쪽으로 가며: 빨강 → 흰 테두리 → 투명. 파란 벽은 어디에도 없다.
      var white = 0;
      for (var x = 0; x < c.width; x++) {
        final (r, g, b) = colorAt(c, x, cy);
        if (alphaAt(c, x, cy) > 200 && r > 240 && g > 240 && b > 240) white++;
        if (alphaAt(c, x, cy) > 60) expect(b, lessThan(math.max(r + 40, 60)), reason: '벽 색이 샜다 $x');
      }
      expect(white, greaterThanOrEqualTo(3));
    });

    test('테두리를 끄면 흰색도 그림자도 없다', () {
      final c = cutSticker(_scene([big]), w, h, mask: _mask([big]), border: false)!;
      for (var x = 0; x < c.width; x++) {
        final (r, g, b) = colorAt(c, x, c.height ~/ 2);
        expect(alphaAt(c, x, c.height ~/ 2) > 60 && r > 240 && g > 200 && b > 200, isFalse);
      }
      // 반투명한 둘레에 섞여 있던 파란 벽 색이 빠졌다.
      var soft = 0;
      for (var y = 0; y < c.height; y++) {
        for (var x = 0; x < c.width; x++) {
          if (alphaAt(c, x, y) < 90 || alphaAt(c, x, y) > 200) continue;
          soft++;
          expect(colorAt(c, x, y).$3, lessThan(100), reason: '$x,$y');
        }
      }
      expect(soft, greaterThan(20));
    });

    test('부스러기는 버리되, 붓으로 더한 것은 작아도 남긴다', () {
      const crumb = (24.0, 180.0, 10.0);
      final px = _scene([big, crumb]);
      final mask = _mask([big, crumb]);
      final plain = cutSticker(px, w, h, mask: mask, border: false)!;
      expect(plain.height, lessThan(100));
      // 가운데만 슥 칠해도 그 조각 전체가 산다.
      final touch = Uint8List(w * h)..fillRange(0, w * h, 128);
      for (var y = 178; y < 182; y++) {
        touch.fillRange(y * w + 20, y * w + 28, 255);
      }
      final kept = cutSticker(px, w, h, mask: mask, touch: touch, border: false)!;
      expect(kept.height, greaterThan(144), reason: '조각의 맨 아래(190)까지');
    });

    test('붓으로 뺀 곳은 비고, 다 빼면 만들 게 없다', () {
      final touch = Uint8List(w * h)..fillRange(0, w * h, 128);
      for (var y = 0; y < 90; y++) {
        touch.fillRange(y * w, (y + 1) * w, 0);
      }
      final half = cutSticker(_scene([big]), w, h, mask: _mask([big]), touch: touch)!;
      expect(half.height, lessThan(65));
      expect(cutSticker(_scene([big]), w, h, mask: _mask([big]), touch: Uint8List(w * h)), isNull);
      expect(cutSticker(_scene([big]), w, h, mask: null), isNull);
    });

    test('사진 끝에서 잘린 쪽엔 테두리를 두르지 않는다', () {
      const low = (80.0, 200.0, 45.0);
      final c = cutSticker(_scene([low]), w, h, mask: _mask([low]))!;
      final x = c.width ~/ 2;
      var last = c.height - 1;
      while (alphaAt(c, x, last) < 128) {
        last--;
      }
      final (r, g, _) = colorAt(c, x, last);
      expect(r, greaterThan(150));
      expect(g, lessThan(120), reason: '맨 아래가 흰 테두리면 안 된다');
    });

    test('둘러싸인 작은 구멍은 흰색으로 메우고 큰 구멍은 둔다', () {
      Uint8List ring(double inner) {
        final px = _scene([big]);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            if (_cover([(80, 90, inner)], x + 0.5, y + 0.5) > 0.5) {
              px.setRange((y * w + x) * 4, (y * w + x) * 4 + 3, [30, 60, 220]);
            }
          }
        }
        return px;
      }

      PersonMask hole(double inner) {
        final m = _mask([big]);
        final cut = _mask([(80.0, 90.0, inner)]);
        for (var i = 0; i < m.values.length; i++) {
          m.values[i] = math.max(0, m.values[i] - cut.values[i]);
        }
        return m;
      }

      final tiny = cutSticker(ring(9), w, h, mask: hole(9))!;
      expect(alphaAt(tiny, tiny.width ~/ 2, tiny.height ~/ 2), greaterThan(240));
      final wide = cutSticker(ring(32), w, h, mask: hole(32))!;
      expect(alphaAt(wide, wide.width ~/ 2, wide.height ~/ 2), 0);
    });

    test('거리 재기는 하나하나 잰 것과 같다', () {
      final dots = {5, 77, 140, 141, 333};
      final d = distanceTo(20, 20, dots.contains);
      for (var i = 0; i < 400; i++) {
        final want = dots
            .map((p) => math.sqrt(math.pow(p % 20 - i % 20, 2) + math.pow(p ~/ 20 - i ~/ 20, 2)))
            .reduce(math.min);
        expect(d[i], closeTo(want, 1e-3));
      }
    });
  });

  test('이름에서 크기를 읽고, 엉뚱한 이름은 내 것이 아니다', () {
    final id = MySticker.name(DateTime.fromMicrosecondsSinceEpoch(12345), 640, 480);
    expect(id, 'my-12345-640x480');
    expect(MySticker.sizeOf(id), const Size(640, 480));
    expect(naturalSize(DecorLayer(n: 1, x: 0, y: 0, size: 1, sticker: id)), const Size(640, 480));
    for (final bad in ['my-1-0x5', '../my-1-5x5', 'my-1-5x5/..', 'heart', null, 'my-1-99999x5']) {
      expect(MySticker.isMine(bad), isFalse, reason: '$bad');
    }
  });

  group('화면', () {
    late Directory dir;
    late String photo;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('sticker');
      photo = '${dir.path}/p.png';
      final (w, h) = _photoSize;
      File(photo).writeAsBytesSync(
        img.encodePng(
          img.Image.fromBytes(width: w, height: h, bytes: _scene([big]).buffer, numChannels: 4),
        ),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Finder key(String k) => find.byKey(ValueKey(k));

    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 120 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(done(), isTrue);
    }

    TestApp app({PersonMask? mask, List<String> mine = const []}) {
      final t = DateTime(2026, 12, 25);
      return TestApp(
        fullEngine: false,
        settings: AppSettings(onboardingDone: true, birthYear: 1998, myStickers: mine),
        permissions: FakePermissionGateway(
          states: {PermissionKind.photosFull: PermissionState.permanentlyDenied}, // 시스템 선택기로
        ),
        extraOverrides: [personSegmenterProvider.overrideWithValue(_Segmenter(mask))],
        projects: [
          Project(id: 'p1', sourcePath: photo, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      )..systemPickResult = photo;
    }

    bool on(WidgetTester tester, String k) =>
        key(k).evaluate().isNotEmpty && tester.widget<ButtonStyleButton>(key(k)).onPressed != null;

    const args = EditorArgs(projectId: 'p1', category: ToolCategory.decor);

    Future<EditorController> openStickers(WidgetTester tester, TestApp a) async {
      await a.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.decor),
      );
      final c = a.container.read(editorControllerProvider(args).notifier)
        ..openTool(ToolRegistry.builtIn[stickerTool]!);
      await settle(tester, () => key('decor.group.mine').evaluate().isNotEmpty);
      await tester.tap(key('decor.group.mine'));
      await tester.pump(const Duration(milliseconds: 300));
      return c;
    }

    testWidgets('내 스티커 탭 → 사진 고르기 → 붙이기 까지, 만든 것이 목록에 남고 뺄 수 있다', (tester) async {
      final a = app(mask: _mask([big]));
      final c = await openStickers(tester, a);
      await tester.tap(key('decor.mine.new'));
      await settle(tester, () => on(tester, 'sticker.use'));
      expect(key('sticker.made'), findsOneWidget);
      await tester.tap(key('sticker.use'));
      await settle(tester, () => c.layers.isNotEmpty);
      final id = c.layers.single.sticker!;
      expect(MySticker.isMine(id), isTrue);
      expect(a.container.read(appSettingsProvider).myStickers, [id]);
      await tester.runAsync(() async {
        final f = File('${(await a.dirs.stickers).path}/$id.png');
        final made = img.decodePng(await f.readAsBytes())!;
        expect(Size(made.width.toDouble(), made.height.toDouble()), MySticker.sizeOf(id));
        expect(made.getPixel(0, 0).a, 0, reason: '투명 바탕');
        // 미리보기·저장이 쓰는 그림 창고에서도 풀린다.
        final images = StickerImages()..mine = (_) async => f;
        await images.load([(tool: stickerTool, layer: c.layers.single)]);
        expect(images[id]?.width, made.width);
        await f.delete();
      });
      unawaited(c.pickLayer(stickerTool, null));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // 화면이 다 돌아온 뒤
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(en.stickerMineHint), findsOneWidget);
      await tester.longPress(key('decor.mine.$id'));
      await settle(tester, () => find.text(en.stickerMineRemoveTitle).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(en.stickerMineRemoveButton));
      await settle(tester, () => a.container.read(appSettingsProvider).myStickers.isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(a.container.read(appSettingsProvider).myStickers, isEmpty);
      expect(c.layers, hasLength(1), reason: '붙인 것은 남는다');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('사람을 못 찾으면 칠해서 오려 낸다', (tester) async {
      final a = app();
      await a.pump(tester);
      unawaited(a.router.push(Routes.stickerWith(photo)));
      await settle(tester, () => key('sticker.cut').evaluate().isNotEmpty);
      expect(find.text(en.stickerNotFound), findsOneWidget);
      expect(on(tester, 'sticker.cut'), isFalse);
      final canvas = tester.getRect(key('ai.erase.canvas'));
      final g = await tester.startGesture(canvas.center - const Offset(60, 0));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(20, 0));
      }
      await g.up();
      await tester.pump();
      expect(on(tester, 'sticker.cut'), isTrue);
      await tester.tap(key('sticker.cut'));
      await settle(tester, () => on(tester, 'sticker.use'));
      // 사진첩에는 투명 PNG 그대로 들어간다.
      await tester.tap(key('sticker.save'));
      await settle(tester, () => a.media.saved.isNotEmpty);
      expect(a.media.saved.single, endsWith('.png'));
      expect(img.decodePng(a.media.savedBytes.single!)!.numChannels, 4);
      // 테두리를 끄면 다시 오려 낸다.
      await tester.tap(key('sticker.border'));
      await tester.pump();
      expect(on(tester, 'sticker.use'), isFalse);
      await settle(tester, () => on(tester, 'sticker.use'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('오리는 중에도 뒤로 가고, 저장을 연달아 눌러도 한 장만 들어간다', (tester) async {
      final a = app(mask: _mask([big]));
      await a.pump(tester);
      unawaited(a.router.push(Routes.stickerWith(photo)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(en.stickerCutting), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(StickerPage), findsNothing);
      // 하던 일이 나간 뒤에 끝나도 탈이 없다.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump();

      unawaited(a.router.push(Routes.stickerWith(photo)));
      await settle(tester, () => on(tester, 'sticker.use'));
      await tester.tap(key('sticker.save'));
      await tester.tap(key('sticker.save'));
      await settle(tester, () => a.media.saved.isNotEmpty);
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
      }
      expect(a.media.saved, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('못 여는 사진은 그렇다고 말한다', (tester) async {
      final a = app();
      await a.pump(tester);
      unawaited(a.router.push(Routes.stickerWith('${dir.path}/none.png')));
      await settle(tester, () => key('sticker.failed').evaluate().isNotEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('무엇을 오릴지 찾기', () {
    SubjectMap map(int on) => (
      width: 100,
      height: 100,
      values: Uint8List.fromList(List.generate(10000, (i) => i < on ? 255 : 0)),
    );
    final person = PersonMask(1, 1, Uint8List.fromList([9]));

    Future<PersonMask?> found(SubjectMap? m) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint());
      final image = await recorder.endRecording().toImage(8, 8);
      return await SubjectSegmenter(_Finder(m), _Segmenter(person)).segment(image);
    }

    test('통째로 찾은 것이 먼저, 없거나 온 사진이면 사람으로', () async {
      expect((await found(map(4000)))!.width, 100);
      for (final none in [null, map(0), map(10), map(9900)]) {
        expect((await found(none))!.values, [9]);
      }
    });

    test('사람 가르기가 끝나지 않으면 기다리다 못 찾은 것으로 친다', () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint());
      final image = await recorder.endRecording().toImage(8, 8);
      final slow = SubjectSegmenter(
        const _Finder(null),
        _Stuck(),
        personLimit: const Duration(milliseconds: 20),
      );
      expect(await slow.segment(image).timeout(const Duration(seconds: 2)), isNull);
    });

    test('기기 기능이 없는 곳에서는 오류 없이 null', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(await PigeonSubjectFinder().find('/x.png'), isNull);
    });
  });

  testWidgets('치우기: 목록에도 작업에도 없는 그림만 지우고, 그림이 없는 것은 목록에서 뺀다', (tester) async {
    final t = DateTime(2026, 12, 25);
    const used = 'my-1-10x10';
    const listed = 'my-2-10x10';
    const lost = 'my-3-10x10';
    const gone = 'my-4-10x10'; // 목록에만 있고 그림이 없다 (백업에서 되살린 폰)
    final stack = EditStack.empty.apply(
      EditOp(
        id: 'a',
        type: stickerTool,
        params: {
          'layers': [const DecorLayer(n: 1, x: 0.5, y: 0.5, size: 0.2, sticker: used).toJson()],
        },
        createdAt: t,
      ),
    );
    final a = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        myStickers: [listed, gone],
      ),
      projects: [
        Project(id: 'p1', sourcePath: '/fake/a.jpg', stack: stack, createdAt: t, updatedAt: t),
      ],
    );
    await a.pump(tester);
    late Directory dir;
    File file(String id) => File('${dir.path}/$id.png');
    await tester.runAsync(() async {
      dir = await a.dirs.stickers;
      for (final id in [used, listed, lost]) {
        await file(id).writeAsBytes([1]);
      }
    });
    var done = false;
    unawaited(a.container.read(myStickersProvider).sweep().then((_) => done = true));
    for (var i = 0; i < 100 && !done; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(done, isTrue);
    expect([used, listed, lost].map((id) => file(id).existsSync()), [true, true, false]);
    expect(a.container.read(appSettingsProvider).myStickers, [listed]);
    for (final id in [used, listed]) {
      file(id).deleteSync();
    }
  });
}
