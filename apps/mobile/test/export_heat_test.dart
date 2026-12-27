import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 폰 압축기 흉내: 원시 RGBA 파일을 받아 JPEG 로 쓴다 (실제 폰에선 Bitmap.compress · ImageIO).
class _FakeJpeg implements JpegEncoder {
  new({this.fail = false, this.wrote});

  final bool fail;

  /// 폰이 이걸 써 버린다 (깨진 결과 흉내). null 이면 제대로 굽는다.
  final List<int>? wrote;
  final calls = <(int, int, int)>[];
  final raws = <String>[];

  @override
  Future<void> encode(
    String rawPath, {
    required int width,
    required int height,
    required int quality,
    required String outPath,
  }) async {
    calls.add((width, height, quality));
    raws.add(rawPath);
    if (fail) throw const EngineException(EngineErrorCode.unknown, 'compress failed');
    if (wrote case final w?) {
      File(outPath).writeAsBytesSync(w);
      return;
    }
    final rgba = File(rawPath).readAsBytesSync();
    expect(rgba.length, width * height * 4, reason: '한 픽셀 4바이트, 줄 사이 빈칸 없음');
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      numChannels: 4,
    );
    File(outPath).writeAsBytesSync(img.encodeJpg(image, quality: quality));
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('heat'));
  tearDown(() {
    DartExporter.maxLongEdge = DartExporter.safeLongEdge;
    dir.deleteSync(recursive: true);
  });

  String photo(int w, int h) {
    final path = '${dir.path}/src.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: w, height: h)..clear(img.ColorRgb8(200, 120, 90))),
    );
    return path;
  }

  Future<ExportResult> save(
    WidgetTester tester,
    DartExporter e,
    String src, {
    bool retouched = false,
  }) async => (await tester.runAsync(
    () => e.export(
      ExportRequest(
        sourcePath: src,
        plan: RenderPlan.build(EditStack.empty),
        outPath: '${dir.path}/out.jpg',
        retouchedLabel: retouched,
      ),
    ),
  ))!;

  List<String> leftovers() => [
    for (final f in dir.listSync())
      if (f.path.endsWith('.rgba') || f.path.endsWith('.native.jpg')) f.path,
  ];

  testWidgets('폰 압축기가 있으면 JPEG 는 그걸로 굽고, 임시 파일은 남기지 않는다', (tester) async {
    final jpeg = _FakeJpeg();
    final r = await save(tester, DartExporter(jpeg: jpeg), photo(64, 48), retouched: true);
    expect(jpeg.calls, [(64, 48, 92)]);
    final bytes = File(r.path).readAsBytesSync();
    final out = img.decodeJpg(bytes)!;
    expect((out.width, out.height), (64, 48));
    expect(out.getPixel(32, 24).r, closeTo(200, 6));
    expect(
      PhotoExif.read(bytes)?.imageIfd[0x010E]?.toString(),
      PhotoExif.retouchedDescription,
      reason: '폰이 구운 JPEG 에도 보정 표기를 넣는다',
    );
    expect(leftovers(), isEmpty);
  });

  testWidgets('폰 압축기가 실패하면 Dart 로 다시 구워 저장은 된다', (tester) async {
    final jpeg = _FakeJpeg(fail: true);
    final r = await save(tester, DartExporter(jpeg: jpeg), photo(64, 48));
    expect(jpeg.calls, hasLength(1));
    final out = img.decodeJpg(File(r.path).readAsBytesSync())!;
    expect((out.width, out.height), (64, 48));
    expect(leftovers(), isEmpty);
  });

  for (final (name, bytes) in [
    ('깨진 파일', [1, 2, 3, 4]),
    ('빈 파일', <int>[]),
  ]) {
    testWidgets('폰 압축기가 $name을 돌려주면 그걸 저장하지 않고 Dart 로 다시 굽는다', (tester) async {
      final jpeg = _FakeJpeg(wrote: bytes);
      final r = await save(tester, DartExporter(jpeg: jpeg), photo(64, 48));
      expect(jpeg.calls, hasLength(1));
      final out = img.decodeJpg(File(r.path).readAsBytesSync());
      expect(out, isNotNull, reason: '저장된 건 제대로 된 JPEG');
      expect((out!.width, out.height), (64, 48));
      expect(leftovers(), isEmpty);
    });
  }

  testWidgets('저장 화질 값을 폰 압축기에 그대로 넘긴다', (tester) async {
    final jpeg = _FakeJpeg();
    await tester.runAsync(
      () => DartExporter(jpeg: jpeg).export(
        ExportRequest(
          sourcePath: photo(16, 16),
          plan: RenderPlan.build(EditStack.empty),
          outPath: '${dir.path}/out.jpg',
          quality: 80,
        ),
      ),
    );
    expect(jpeg.calls.single.$3, 80);
  });

  testWidgets('PNG 저장은 폰 압축기를 쓰지 않는다', (tester) async {
    final jpeg = _FakeJpeg();
    await tester.runAsync(
      () => DartExporter(jpeg: jpeg).export(
        ExportRequest(
          sourcePath: photo(16, 16),
          plan: RenderPlan.build(EditStack.empty),
          outPath: '${dir.path}/out.png',
          format: ImageFormat.png,
        ),
      ),
    );
    expect(jpeg.calls, isEmpty);
  });

  group('뜨거우면 작게 저장', () {
    // 큰 크기(5712)가 켜진 폰에서 긴 변 4500 사진: 보통은 그대로, 뜨거우면 어느 폰이든 되는 4096 으로.
    setUp(() => DartExporter.maxLongEdge = DartExporter.bigLongEdge);

    // 심함(2)까지는 크게 — 손님은 화질을 본다. 위험(3, OS 가 카메라를 끄기 직전)만 작게 (오너 2026-12-27).
    for (final (level, edge) in [(0, 4500), (1, 4500), (2, 4500), (3, 4096)]) {
      testWidgets('발열 $level 단계면 긴 변 $edge', (tester) async {
        final e = DartExporter(heat: () async => level);
        final before = DartExporter.cooledSaves;
        final r = await save(tester, e, photo(4500, 60));
        expect(r.width, edge);
        expect(DartExporter.cooledSince(before), edge == 4096, reason: '작게 저장했을 때만 알린다');
      });
    }

    testWidgets('발열을 못 읽으면 크게 저장한다 (막지 않는다)', (tester) async {
      final e = DartExporter(heat: () async => throw StateError('no device'));
      final r = await save(tester, e, photo(4500, 60));
      expect(r.width, 4500);
    });

    testWidgets('큰 크기가 꺼진 폰은 발열을 묻지도 않는다', (tester) async {
      DartExporter.maxLongEdge = DartExporter.safeLongEdge;
      var asked = 0;
      final e = DartExporter(
        heat: () async {
          asked++;
          return 3;
        },
      );
      final before = DartExporter.cooledSaves;
      final r = await save(tester, e, photo(4500, 60));
      expect((r.width, asked), (4096, 0));
      expect(DartExporter.cooledSince(before), isFalse, reason: '원래 작은 폰은 뜨거워서 줄인 게 아니다');
    });
  });
}
