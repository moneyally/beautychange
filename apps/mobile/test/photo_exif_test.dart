// 사진 정보(EXIF·XMP): 위치 지우기·위치 옮기기·보정 표기 (설정 '위치 정보 남기기'·'보정한 사진 표기 넣기').
// 견본 test/fixtures/exif/gps.{jpg,heic,png,webp} = 32×24 단색 + 가짜 위치(37°33′12.5″N 126°58′40.25″E) + XMP 위치.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List fixture(String name) => File('test/fixtures/exif/$name').readAsBytesSync();

String? latRef(Uint8List b) => PhotoExif.gps(b)?[0x0001]?.toString();

void main() {
  for (final name in ['gps.jpg', 'gps.heic', 'gps.png', 'gps.webp']) {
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

  test('PNG 는 고친 조각의 확인값까지 맞춘다 (안 맞으면 다른 앱이 깨진 파일로 본다)', () {
    final b = fixture('gps.png');
    PhotoExif.stripLocation(b);
    final d = ByteData.sublistView(b);
    final seen = <String>[];
    for (var p = 8; p < b.length;) {
      final len = d.getUint32(p);
      final zip = gzip.encode(b.sublist(p + 4, p + 8 + len)); // gzip 끝 8바이트 = CRC32 · 길이
      final crc = ByteData.sublistView(
        Uint8List.fromList(zip),
        zip.length - 8,
      ).getUint32(0, Endian.little);
      seen.add(latin1.decode(b.sublist(p + 4, p + 8)));
      expect(d.getUint32(p + 8 + len), crc, reason: seen.last);
      p += 12 + len;
    }
    expect(seen, containsAll(['eXIf', 'iTXt', 'IEND']));
    expect(img.decodePng(b)!.getPixel(3, 3).r, 200);
  });

  group('위치를 지울 수 있는 파일인지', () {
    Uint8List png(String type, List<int> body) {
      final plain = img.encodePng(img.Image(width: 4, height: 4));
      final head = ByteData(4)..setUint32(0, body.length);
      return Uint8List.fromList([
        ...plain.sublist(0, 33), // 표식 + IHDR
        ...head.buffer.asUint8List(),
        ...latin1.encode(type),
        ...body,
        0, 0, 0, 0,
        ...plain.sublist(33),
      ]);
    }

    test('아는 형식은 위치가 있든 없든 된다', () {
      for (final name in ['gps.jpg', 'gps.heic', 'gps.png', 'gps.webp']) {
        final b = fixture(name);
        expect(PhotoExif.canStripLocation(b), isTrue, reason: name);
        PhotoExif.stripLocation(b);
        expect(PhotoExif.canStripLocation(b), isTrue, reason: '$name 지운 뒤');
      }
      final im = img.Image(width: 4, height: 4);
      for (final b in [
        img.encodeJpg(im),
        img.encodePng(im),
        img.encodeGif(im),
        img.encodeBmp(im),
      ]) {
        expect(PhotoExif.canStripLocation(b), isTrue);
      }
      expect(PhotoExif.canStripLocation(png('tEXt', latin1.encode('Title\x00hi'))), isTrue);
    });

    test('모르는 형식·잘린 파일·눌러 담은 사진 정보는 안 된다', () {
      final tiff = img.encodeTiff(img.Image(width: 4, height: 4));
      expect(PhotoExif.canStripLocation(tiff), isFalse);
      expect(PhotoExif.canStripLocation(Uint8List(0)), isFalse);
      for (final name in ['gps.jpg', 'gps.heic', 'gps.png', 'gps.webp']) {
        final b = fixture(name);
        expect(PhotoExif.canStripLocation(b.sublist(0, 120)), isFalse, reason: name);
      }
      // 사진 정보 머리가 깨진 JPEG.
      final broken = fixture('gps.jpg');
      broken[PhotoExif.tiffRange(broken)!.$1] = 0;
      expect(PhotoExif.canStripLocation(broken), isFalse);
      for (final (type, body) in [
        ('zTXt', 'Raw profile type exif\x00\x00xx'),
        ('tEXt', 'Raw profile type APP1\x00abcd'),
        ('iTXt', 'XML:com.adobe.xmp\x00\x01\x00\x00\x00xx'),
      ]) {
        expect(PhotoExif.canStripLocation(png(type, latin1.encode(body))), isFalse, reason: body);
      }
    });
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
      final copy = (await dirs.originalForLibrary(src.path, keepLocation: false))!;
      expect(copy.temp, isTrue);
      expect(copy.path, endsWith('.heic'));
      expect(PhotoExif.gps(File(copy.path).readAsBytesSync()), isNull);
      expect(src.readAsBytesSync(), before);
      await dirs.discard(copy.path);
      expect(File(copy.path).existsSync(), isFalse);
      await dirs.discard(copy.path); // 두 번 지워도 괜찮다
    });

    test('위치가 남았는지 모르는 사진은 보정한 사진만 넣고, 그랬다고 한 번 알린다', () async {
      final src = File('${root.path}/a.tif')
        ..writeAsBytesSync(img.encodeTiff(img.Image(width: 4, height: 4)));
      final media = _Media();
      final saver = LibrarySaver(media: media, dirs: () async => AppDirs(root));
      Future<bool> save({required bool keep}) =>
          saver.save('/out.jpg', album: 'A', keepLocation: keep, original: src.path);
      expect(await save(keep: false), isTrue);
      expect(media.saved, ['/out.jpg']);
      expect([saver.takeSkippedOriginal(), saver.takeSkippedOriginal()], [true, false]);
      // 위치를 남기기로 했으면 그대로 넣는다.
      expect(await save(keep: true), isTrue);
      expect(media.saved, ['/out.jpg', '/out.jpg', src.path]);
      expect(saver.takeSkippedOriginal(), isFalse);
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

class _Media implements MediaLibrary {
  final saved = <String>[];

  @override
  Future<String> save(String path, {String album = ''}) async {
    saved.add(path);
    return path;
  }
}
