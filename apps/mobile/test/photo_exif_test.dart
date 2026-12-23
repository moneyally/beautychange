// 사진 정보(EXIF·XMP): 위치 지우기·위치 옮기기·보정 표기 (설정 '위치 정보 남기기'·'보정한 사진 표기 넣기').
// 견본 test/fixtures/exif/gps.{jpg,heic} = 32×24 단색 + 가짜 위치(37°33′12.5″N 126°58′40.25″E) + XMP 위치.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List fixture(String name) => File('test/fixtures/exif/$name').readAsBytesSync();

String? latRef(Uint8List b) => PhotoExif.gps(b)?[0x0001]?.toString();

void main() {
  for (final name in ['gps.jpg', 'gps.heic']) {
    group(name, () {
      test('사진 정보와 위치를 읽는다', () {
        final b = fixture(name);
        expect(PhotoExif.tiffRange(b), isNotNull);
        expect(latRef(b), 'N');
        expect(PhotoExif.read(b)!.imageIfd[0x010F]?.toString(), 'TestMaker');
      });

      test('위치만 지운다: 크기 그대로, 위치·XMP 위치는 없고 다른 정보는 남는다', () {
        final b = fixture(name);
        final before = b.length;
        expect(PhotoExif.stripLocation(b), isTrue);
        expect(b.length, before);
        expect(PhotoExif.gps(b), isNull);
        expect(PhotoExif.read(b)!.imageIfd[0x010F]?.toString(), 'TestMaker');
        final text = latin1.decode(b);
        expect(text.contains('37,33'), isFalse);
        expect(text.contains('385/10'), isFalse);
        expect(text.contains('exif:GPSLatitude="'), isTrue); // 태그 모양은 그대로 (XML 안 깨짐)
        expect(PhotoExif.stripLocation(b), isFalse); // 두 번째는 지울 게 없다
      });
    });
  }

  test('JPEG 위치를 지워도 그림은 한 점도 안 바뀐다 (다시 굽지 않음)', () {
    final b = fixture('gps.jpg');
    final a = img.decodeJpg(Uint8List.fromList(b))!;
    PhotoExif.stripLocation(b);
    final c = img.decodeJpg(b)!;
    expect(c.width, a.width);
    expect(c.getBytes(), a.getBytes());
    expect(PhotoExif.read(b)!.imageIfd[0x0112]?.toInt(), 6); // 방향 정보는 남는다
  });

  test('사진 정보가 없는 파일은 건드리지 않는다', () {
    final jpeg = img.encodeJpg(img.Image(width: 4, height: 4));
    final copy = Uint8List.fromList(jpeg);
    expect(PhotoExif.tiffRange(jpeg), isNull);
    expect(PhotoExif.stripLocation(jpeg), isFalse);
    expect(jpeg, copy);
    expect(PhotoExif.tiffRange(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('저장본에 원본 위치를 옮기고 보정 표기를 넣는다', () {
    final gps = PhotoExif.gps(fixture('gps.heic'));
    final out = img.encodeJpg(img.Image(width: 8, height: 8));
    final stamped = PhotoExif.stamp(out, gps: gps, retouched: true);
    expect(latRef(stamped), 'N');
    expect(PhotoExif.gps(stamped)![0x0002]!.toString(), contains('37'));
    final exif = PhotoExif.read(stamped)!;
    expect(exif.imageIfd[0x010E]?.toString(), PhotoExif.retouchedDescription);
    expect(exif.imageIfd[0x0131]?.toString(), PhotoExif.software);
    expect(img.decodeJpg(stamped), isNotNull);
  });

  test('넣을 게 없으면 저장본 그대로 (위치 없음·표기 끔)', () {
    final out = img.encodeJpg(img.Image(width: 8, height: 8));
    expect(identical(PhotoExif.stamp(out), out), isTrue);
    final onlyLabel = PhotoExif.stamp(out, retouched: true);
    expect(PhotoExif.gps(onlyLabel), isNull);
  });

  group('저장기 (설정 스위치)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('exif'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<Uint8List> export(WidgetTester tester, {bool keep = false, bool label = false}) async {
      final src = '${dir.path}/src.jpg';
      File(src).writeAsBytesSync(fixture('gps.jpg'));
      final out = '${dir.path}/out_${keep}_$label.jpg';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: RenderPlan.build(EditStack.empty),
            outPath: out,
            keepLocation: keep,
            retouchedLabel: label,
          ),
        ),
      );
      return File(out).readAsBytesSync();
    }

    testWidgets('기본(위치 끔·표기 끔): 저장본엔 위치도 표기도 없다', (tester) async {
      final b = await export(tester);
      expect(PhotoExif.gps(b), isNull);
      expect(PhotoExif.read(b)?.imageIfd[0x010E], isNull);
    });

    testWidgets('위치 정보 남기기를 켜면 원본 위치를 저장본에 옮긴다', (tester) async {
      final b = await export(tester, keep: true);
      expect(latRef(b), 'N');
      expect(PhotoExif.read(b)!.imageIfd[0x010E], isNull);
    });

    testWidgets('보정한 사진 표기를 켜면 사진 정보에 표기가 들어간다 (위치는 그대로 빠짐)', (tester) async {
      final b = await export(tester, label: true);
      expect(PhotoExif.read(b)!.imageIfd[0x010E]?.toString(), PhotoExif.retouchedDescription);
      expect(PhotoExif.gps(b), isNull);
    });
  });

  group('보관함에 넣을 원본 (AppDirs.originalForLibrary)', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('dirs'));
    tearDown(() => root.deleteSync(recursive: true));

    test('위치를 지워야 하면 지운 복사본을 만들고 원본 파일은 그대로 둔다', () async {
      final src = File('${root.path}/a.heic')..writeAsBytesSync(fixture('gps.heic'));
      final before = src.readAsBytesSync();
      final dirs = AppDirs(root);
      final copy = await dirs.originalForLibrary(src.path, keepLocation: false);
      expect(copy.temp, isTrue);
      expect(copy.path, endsWith('.heic'));
      expect(PhotoExif.gps(File(copy.path).readAsBytesSync()), isNull);
      expect(src.readAsBytesSync(), before);
      await dirs.discard(copy.path);
      expect(File(copy.path).existsSync(), isFalse);
      await dirs.discard(copy.path); // 두 번 지워도 괜찮다
    });

    test('위치를 남기거나 지울 위치가 없으면 원본 그대로', () async {
      final dirs = AppDirs(root);
      final src = File('${root.path}/a.jpg')..writeAsBytesSync(fixture('gps.jpg'));
      expect(await dirs.originalForLibrary(src.path, keepLocation: true), (
        path: src.path,
        temp: false,
      ));
      final plain = File('${root.path}/b.jpg')
        ..writeAsBytesSync(img.encodeJpg(img.Image(width: 4, height: 4)));
      expect(await dirs.originalForLibrary(plain.path, keepLocation: false), (
        path: plain.path,
        temp: false,
      ));
    });
  });
}
