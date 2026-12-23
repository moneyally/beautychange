import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 날짜 도장 (overlay.datestamp): 촬영일을 모서리에, 미리보기와 저장이 같게.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('stamp'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderPlan plan(Map<String, Object?> params) => RenderPlan.build(
    EditStack.empty.apply(
      EditOp(id: 'd', type: 'overlay.datestamp', params: params, createdAt: DateTime(2026, 12, 23)),
    ),
  );

  test("도장 글자: 디카는 '연 월 일, 필름은 월 일 '연, 미니멀은 점으로", () {
    final d = DateTime(2026, 3, 7);
    expect(stampText(d, 'digicam'), "'26 03 07");
    expect(stampText(d, 'film'), "03 07 '26");
    expect(stampText(d, 'minimal'), '2026.03.07');
  });

  test('EXIF 날짜 글자를 읽고, 모양이 틀리면 버린다', () {
    expect(parseExifDate('2024:05:06 10:11:12'), DateTime(2024, 5, 6));
    expect(parseExifDate('0000:00:00 00:00:00'), isNull);
    expect(parseExifDate('2024-05-06'), isNull);
  });

  test('도장 모양 선택지가 tools.yaml 과 같고, 편집기·실시간 렌더러가 연다', () {
    final t = ToolRegistry.builtIn['overlay.datestamp']!;
    expect(t.params.firstWhere((p) => p.name == 'style').values, stampStyles);
    expect(editorSupports(t), isTrue);
    expect(liveSupportsTool(t), isTrue);
    expect(LiveRecipe.from(plan({'style': 'film', 'corner': 'bottom_left'})).stamp, (
      style: 'film',
      corner: 'bottom_left',
    ));
    expect(LiveRecipe.from(RenderPlan.build(EditStack.empty)).stamp, isNull);
  });

  testWidgets('촬영일은 사진 정보(JPEG·HEIC)에서, 없으면 파일 날짜로 읽는다', (tester) async {
    final jpg = File('${dir.path}/a.jpg');
    final image = img.Image(width: 16, height: 16)
      ..exif.exifIfd['DateTimeOriginal'] = '2024:05:06 10:11:12';
    jpg.writeAsBytesSync(img.encodeJpg(image));
    expect(await tester.runAsync(() => photoDate(jpg.path)), DateTime(2024, 5, 6));

    // 아이폰 기본 HEIC 도 사진 정보에서 (예전엔 파일 날짜로 떨어졌다).
    final heic = File('${dir.path}/c.heic')
      ..writeAsBytesSync(File('test/fixtures/exif/gps.heic').readAsBytesSync());
    expect(await tester.runAsync(() => photoDate(heic.path)), DateTime(2025, 4, 5));

    final png = File('${dir.path}/b.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 4)));
    final when = DateTime(2023, 1, 2, 3, 4);
    png.setLastModifiedSync(when);
    expect(await tester.runAsync(() => photoDate(png.path)), when);
  });

  Future<img.Image> save(WidgetTester tester, Map<String, Object?> params) async {
    final src = '${dir.path}/src_${params.hashCode}.png';
    File(src)
      ..writeAsBytesSync(
        img.encodePng(img.Image(width: 600, height: 400)..clear(img.ColorRgb8(30, 30, 30))),
      )
      ..setLastModifiedSync(DateTime(2026, 8, 8));
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(sourcePath: src, plan: plan(params), outPath: out, format: ImageFormat.png),
      ),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  /// [x0]~[x1]·[y0]~[y1] 안에서 조건을 맞는 점 수.
  int count(img.Image im, int x0, int x1, int y0, int y1, bool Function(img.Pixel p) ok) {
    var n = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        if (ok(im.getPixel(x, y))) n++;
      }
    }
    return n;
  }

  bool orange(img.Pixel p) => p.r > 150 && p.r > p.b + 100;

  testWidgets('디카 도장은 오른쪽 아래에 주황 숫자, 왼쪽 아래는 그대로', (tester) async {
    final out = await save(tester, {'style': 'digicam', 'corner': 'bottom_right'});
    expect(count(out, 400, 600, 330, 400, orange), greaterThan(100));
    expect(count(out, 0, 200, 330, 400, orange), 0);
    expect(count(out, 0, 600, 0, 300, orange), 0, reason: '위쪽은 그대로');
  });

  testWidgets('왼쪽 아래를 고르면 왼쪽에, 미니멀은 흰 글자로', (tester) async {
    final left = await save(tester, {'style': 'film', 'corner': 'bottom_left'});
    expect(count(left, 0, 200, 330, 400, orange), greaterThan(80));
    expect(count(left, 400, 600, 330, 400, orange), 0);
    final minimal = await save(tester, {'style': 'minimal', 'corner': 'bottom_right'});
    expect(
      count(minimal, 400, 600, 330, 400, (p) => p.r > 180 && p.g > 180 && p.b > 180),
      greaterThan(30),
    );
    expect(count(minimal, 400, 600, 330, 400, orange), 0);
  });

  testWidgets('편집기 미리보기에도 같은 도장 층이 그려진다', (tester) async {
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 30, height: 20)..clear(img.ColorRgb8(90, 140, 200))),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: LivePhoto(
              sourcePath: path,
              plan: plan({'style': 'digicam', 'corner': 'bottom_right'}),
              luts: LutCache(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('editor.live.stamp')), findsOneWidget);
  });
}
