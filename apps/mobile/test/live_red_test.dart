import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_red.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 붉은기 줄이기: 정해 둔 살색이 아니라 그 사람 피부색 기준으로, 붉은 데만.
const _n = 400;
const _pale = (236, 208, 196);
const _tan = (176, 128, 100);

class _Faces implements FaceLocator {
  new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

/// 피부 [skin] 얼굴: 왼볼은 [red], 입술은 진한 분홍, 오른쪽 이마 위는 붉은 머리카락.
img.Image _face((int, int, int) skin, {(int, int, int)? red}) {
  final im = img.Image(width: _n, height: _n);
  void dot(double cx, double cy, double rx, double ry, (int, int, int) c) {
    for (final p in im) {
      final (dx, dy) = ((p.x / _n - cx) / rx, (p.y / _n - cy) / ry);
      if (dx * dx + dy * dy <= 1) p.setRgb(c.$1, c.$2, c.$3);
    }
  }

  im.clear(img.ColorRgb8(skin.$1, skin.$2, skin.$3));
  if (red != null) dot(0.39, 0.56, 0.06, 0.05, red);
  dot(0.5, 0.64, 0.05, 0.02, (205, 70, 90));
  dot(0.62, 0.30, 0.05, 0.03, (90, 25, 25));
  return im;
}

RenderPlan _plan(List<(String, Map<String, Object?>)> ops, {OpTarget target = OpTarget.none}) {
  var stack = EditStack.empty;
  for (final (i, (type, params)) in ops.indexed) {
    stack = stack.apply(
      EditOp(id: '$i', type: type, params: params, target: target, createdAt: DateTime(2026)),
    );
  }
  return RenderPlan.build(stack);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('red'));
  tearDown(() => dir.deleteSync(recursive: true));

  const flushedPale = (232, 168, 160);
  const flushedTan = (178, 104, 88);
  RedMap? map(img.Image im) =>
      redMapIn(im.convert(numChannels: 4).toUint8List(), _n, _n, testFace());

  Future<img.Image> save(
    WidgetTester tester,
    img.Image src,
    List<(String, Map<String, Object?>)> ops, {
    List<FaceGeometry>? faces,
    OpTarget target = OpTarget.none,
  }) async {
    final path = '${dir.path}/s.png';
    File(path).writeAsBytesSync(img.encodePng(src));
    final out = '${dir.path}/o.png';
    await tester.runAsync(
      () => DartExporter(faces: FaceStore(_Faces(faces ?? [testFace()]))).export(
        ExportRequest(
          sourcePath: path,
          plan: _plan(ops, target: target),
          outPath: out,
          format: ImageFormat.png,
        ),
      ),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  img.Pixel at(img.Image i, double x, double y) => i.getPixel((x * _n).round(), (y * _n).round());
  int redness(img.Pixel p) => p.r.toInt() - p.g.toInt();

  group('붉은 자리 찾기', () {
    test('밝은 피부든 어두운 피부든 자기 피부색을 기준으로 붉은 볼만 찾는다', () {
      for (final (skin, red) in const [(_pale, flushedPale), (_tan, flushedTan)]) {
        final m = map(_face(skin, red: red))!;
        final t = m.tone;
        expect((t.r * 255 - skin.$1).abs(), lessThan(4), reason: '$skin');
        expect((t.g * 255 - skin.$2).abs(), lessThan(4), reason: '$skin');
        int alpha(double x, double y) {
          final i = ((x - m.box.left) / m.box.width * m.cols).floor();
          final j = ((y - m.box.top) / m.box.height * m.rows).floor();
          return m.alpha[j * m.cols + i];
        }

        expect(alpha(0.39, 0.56), greaterThan(200), reason: '붉은 볼 $skin');
        expect(alpha(0.61, 0.56), lessThan(20), reason: '멀쩡한 볼 $skin');
        expect(alpha(0.5, 0.64), 0, reason: '입술 $skin');
        expect(alpha(0.62, 0.30), lessThan(20), reason: '붉은 머리카락 $skin');
      }
    });

    test('붉은 데가 없는 얼굴·점이 모자란 얼굴이면 없음', () {
      expect(map(_face(_pale)), isNull);
      expect(map(_face(_tan)), isNull);
      const few = FaceGeometry(oval: [], leftEye: [], rightEye: []);
      expect(redMapIn(Uint8List(16), 2, 2, few), isNull);
    });
  });

  group('그리기', () {
    testWidgets('붉은 볼만 가라앉고 멀쩡한 피부·입술·머리카락·얼굴 밖은 그대로. 밝기는 안 변한다', (tester) async {
      final src = _face(_pale, red: flushedPale);
      final o = await save(tester, src, [
        (rednessTool, {'amount': 100}),
      ]);
      final (a, b) = (at(src, 0.39, 0.56), at(o, 0.39, 0.56));
      final own = _pale.$1 - _pale.$2;
      expect(redness(b), lessThan(redness(a) * 0.65));
      expect(redness(b), greaterThan(own - 6), reason: '자기 피부색보다 더 빼지 않는다 (푸르스름해지지 않게)');
      double lum(img.Pixel p) => 0.3 * p.r + 0.59 * p.g + 0.11 * p.b;
      expect((lum(a) - lum(b)).abs(), lessThan(4));
      for (final (x, y) in const [(0.61, 0.56), (0.5, 0.64), (0.62, 0.30), (0.05, 0.05)]) {
        final (p, q) = (at(src, x, y), at(o, x, y));
        expect(
          (p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs(),
          lessThan(6),
          reason: '($x,$y)',
        );
      }
    });

    testWidgets('세기만큼 줄고, 다른 사람에게만 걸면 이 사람은 그대로', (tester) async {
      final src = _face(_pale, red: flushedPale);
      Future<int> cheek(int amount, {OpTarget target = OpTarget.none}) async => redness(
        at(
          await save(tester, src, [
            (rednessTool, {'amount': amount}),
          ], target: target),
          0.39,
          0.56,
        ),
      );
      final (none, half, full) = (await cheek(0), await cheek(50), await cheek(100));
      expect(none, flushedPale.$1 - flushedPale.$2);
      expect(half, lessThan(none - 5));
      expect(full, lessThan(half - 5));
      expect(await cheek(100, target: OpTarget(faceId: faceIdOf(testFace()))), full);
      expect(await cheek(100, target: const OpTarget(faceId: 1001)), none);
    });

    testWidgets('흑백 필터 위에서도 색이 새지 않는다', (tester) async {
      final mono = builtInFilters.firstWhere((f) => f.category == 'bw');
      final o = await save(tester, _face(_pale, red: flushedPale), [
        (rednessTool, {'amount': 100}),
        ('filter.lut', {'filter': mono.id, 'amount': 100}),
      ]);
      final (cheek, clean) = (at(o, 0.39, 0.56), at(o, 0.61, 0.56));
      expect(((cheek.r - cheek.b) - (clean.r - clean.b)).abs(), lessThan(5));
    });
  });

  test('계획에서 읽는다. 원탭 보정엔 안 들어간다', () {
    final h = healOf(
      _plan([
        (rednessTool, {'amount': 40}),
      ]),
    );
    expect(h.red, 0.4);
    expect(h.isEmpty, isFalse);
    expect(h.jobFor([testFace()]).isEmpty, isTrue, reason: '붉은 자리가 없는 얼굴');
    // 세기가 바뀌면 다른 일로 본다 (같다고 보면 막대를 끌어도 미리보기가 안 바뀐다).
    final face = testFace().withMarks(red: map(_face(_pale, red: flushedPale)));
    expect(h.jobFor([face]), h.jobFor([face]));
    expect(h.jobFor([face]), isNot(const Heal(red: 0.8).jobFor([face])));
    expect(
      healOf(
        _plan([
          ('beauty.auto', {'amount': 100}),
        ]),
      ).red,
      0,
    );
  });

  for (final (name, red, shown) in [('붉은 데가 있는', flushedPale, true), ('깨끗한', null, false)]) {
    testWidgets('편집기: $name 얼굴이면 붉은기 도구가 ${shown ? '보인다' : '안 보인다'}', (tester) async {
      final path = '${dir.path}/e.png';
      File(path).writeAsBytesSync(img.encodePng(_face(_pale, red: red)));
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces([testFace()]),
        projects: [
          Project(
            id: 'p',
            sourcePath: path,
            stack: EditStack.empty,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ],
      );
      await app.pump(tester, location: Routes.editorWith(project: 'p'));
      const args = EditorArgs(projectId: 'p');
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (app.container.read(editorControllerProvider(args)).faces != null) break;
      }
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.hasFace, isTrue);
      expect(
        c.toolsIn(ToolCategory.beauty).map((t) => t.id),
        shown ? contains(rednessTool) : isNot(contains(rednessTool)),
      );
    });
  }
}
