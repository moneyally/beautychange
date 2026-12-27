import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:beautychange/features/id_photo/id_photo_edit_page.dart';
import 'package:beautychange/features/id_photo/id_photo_maker.dart';
import 'package:beautychange/features/id_photo/id_photo_page.dart';
import 'package:beautychange/features/id_photo/id_photo_pixels.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 그림: 회녹색 벽 앞의 사람(살색 타원 머리 + 남색 몸). 벽에는 busy 면 무늬.
const _w = 600;
const _h = 800;
bool _isHead(num x, num y) => math.pow((x - 300) / 110, 2) + math.pow((y - 300) / 150, 2) <= 1;
bool _isPerson(num x, num y) =>
    _isHead(x, y) || (y > 430 && (x - 300).abs() < 90 + (y - 430) * 0.6);

Uint8List _photo({(int, int, int) wall = (150, 160, 150), bool busy = false}) {
  final im = img.Image(width: _w, height: _h);
  for (final p in im) {
    final (r, g, b) = _isHead(p.x, p.y)
        ? (225, 185, 165)
        : _isPerson(p.x, p.y)
        ? (40, 45, 80)
        : busy && (p.x ~/ 8 + p.y ~/ 8).isEven
        ? (250, 200, 220)
        : wall;
    p.setRgb(r, g, b);
  }
  return img.encodePng(im);
}

PersonMask _mask() {
  const n = 128;
  final v = Uint8List(n * n);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      v[y * n + x] = _isPerson((x + 0.5) / n * _w, (y + 0.5) / n * _h) ? 255 : 0;
    }
  }
  return PersonMask(n, n, v);
}

class _Segmenter implements PersonSegmenter {
  new(this.mask);
  final PersonMask? mask;
  int calls = 0;
  @override
  Future<PersonMask?> segment(ui.Image upright) async {
    calls++;
    return mask;
  }
}

/// 끝나지 않는 사람 가르기 (아주 느린 기기).
class _StuckSegmenter implements PersonSegmenter {
  @override
  Future<PersonMask?> segment(ui.Image upright) => Completer<PersonMask?>().future;
}

/// 머리 타원에 맞춘 얼굴 점. 턱 = 450, 눈 = 300 (정수리 어림 = 150 = 타원 꼭대기).
class _Face implements FaceLocator {
  const new({this.nose = 300});
  final double nose;
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async {
    Offset p(double x, double y) => Offset(x / _w, y / _h);
    List<Offset> eye(double cx) => [
      for (var i = 0; i < 16; i++)
        p(cx + 20 * math.cos(i / 16 * 2 * math.pi), 300 + 7 * math.sin(i / 16 * 2 * math.pi)),
    ];
    return [
      FaceGeometry(
        oval: [
          for (var i = 0; i < 36; i++)
            p(
              300 + 95 * math.cos(i / 36 * 2 * math.pi),
              330 + 120 * math.sin(i / 36 * 2 * math.pi),
            ),
        ],
        leftEye: eye(255),
        rightEye: eye(345),
        mouth: [p(275, 400), p(300, 405), p(325, 400)],
        upperLip: [p(275, 392), p(300, 388), p(325, 392)],
        leftBrow: [p(235, 280), p(255, 275), p(275, 280)],
        rightBrow: [p(325, 280), p(345, 275), p(365, 280)],
        noseBottom: [p(nose - 10, 355), p(nose, 358), p(nose + 10, 355)],
        leftCheek: [p(230, 350)],
        rightCheek: [p(370, 350)],
      ),
    ];
  }
}

IdPhotoSpec _spec(String id) => builtInIdPhotos.firstWhere((s) => s.id == id);

void main() {
  late Directory dir;
  late String file;

  /// 피부 보정으로 구운 파일들.
  final baked = <String>[];
  var exportFails = false;
  setUp(() {
    baked.clear();
    exportFails = false;
    dir = Directory.systemTemp.createTempSync('idphoto');
    file = '${dir.path}/a.png';
    File(file).writeAsBytesSync(_photo());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  IdPhotoMaker maker({
    PersonMask? mask,
    PersonSegmenter? segmenter,
    FakeMediaLibrary? media,
    FaceLocator face = const _Face(),
  }) => IdPhotoMaker(
    faces: FaceStore(face),
    segmenter: segmenter ?? _Segmenter(mask),
    segmentLimit: const Duration(milliseconds: 300),
    export: (r) async {
      baked.add(r.outPath);
      if (exportFails) throw StateError('x');
      File(r.sourcePath).copySync(r.outPath);
    },
    media: media ?? FakeMediaLibrary(),
    dirs: () async => AppDirs(dir),
  );

  group('규격표', () {
    test('제출용은 전부 자르기만 (외교부: 보정·합성·AI 불가), AI 결과는 자유 용도로만 간다', () {
      for (final s in builtInIdPhotos.where((s) => s.section == 'official')) {
        expect(s.edit, IdPhotoEdit.cropOnly, reason: s.id);
      }
      expect(_spec(idPhotoAiSpec).edit, IdPhotoEdit.full);
      expect(builtInAiTemplates.map((t) => t.id), contains(idPhotoAiTemplate));
    });
  });

  group('픽셀', () {
    test('상자 평균은 하나씩 더한 것과 같다', () {
      final rnd = math.Random(3);
      const w = 9;
      const h = 7;
      const r = 2;
      final src = Float32List.fromList([for (var i = 0; i < w * h; i++) rnd.nextDouble()]);
      final got = boxMean(src, w, h, r);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          var sum = 0.0;
          var n = 0;
          for (var j = math.max(0, y - r); j <= math.min(h - 1, y + r); j++) {
            for (var i = math.max(0, x - r); i <= math.min(w - 1, x + r); i++) {
              sum += src[j * w + i];
              n++;
            }
          }
          expect(got[y * w + x], closeTo(sum / n, 1e-5));
        }
      }
    });

    test('배경만 새 색이 되고 사람은 그대로, 둘레에 옛 벽 색이 안 남는다', () {
      for (final busy in [false, true]) {
        final im = img.decodePng(_photo(busy: busy))!.convert(numChannels: 4);
        final rgba = im.toUint8List();
        final alpha = refineMask(_mask(), rgba, _w, _h);
        final out = replaceBackground(rgba, _w, _h, alpha, 0xFFFFFF);
        (int, int, int) at(int x, int y) {
          final i = (y * _w + x) * 4;
          return (out[i], out[i + 1], out[i + 2]);
        }

        expect(at(20, 20), (255, 255, 255));
        expect(at(300, 300), (225, 185, 165), reason: '얼굴 색은 1도 안 바뀐다');
        expect(at(300, 700), (40, 45, 80));
        // 어수선한 벽이면 둘레를 더 조인다: 머리 옆 3~10px 띠에 옛 무늬가 얼룩으로 남지 않는다.
        var dirty = 0;
        for (var a = 0; a < 360; a += 2) {
          for (var d = 3; d <= 10; d++) {
            final x = (300 + (110 + d) * math.cos(a * math.pi / 180)).round();
            final y = (300 + (150 + d) * math.sin(a * math.pi / 180)).round();
            if (_isPerson(x, y) || y > 380) continue;
            final (r, g, b) = at(x, y);
            if (math.min(r, math.min(g, b)) < 225) dirty++;
          }
        }
        printOnFailure('busy=$busy dirty=$dirty');
        expect(dirty, lessThan(60), reason: 'busy=$busy');
        // 머리에서 12px 밖이면 이미 새 배경 (옛 벽·무늬 띠가 없다).
        for (final x in [300 - 110 - 12, 300 + 110 + 12]) {
          final (r, g, b) = at(x, 300);
          expect(math.min(r, math.min(g, b)), greaterThan(235), reason: 'busy=$busy x=$x');
        }
      }
    });

    test('JPEG 에 화질(DPI)이 적히고, 용량 상한 안에서 가장 좋은 화질을 고른다', () {
      final rnd = math.Random(1);
      final rgba = Uint8List.fromList([
        for (var i = 0; i < 354 * 472; i++) ...[
          rnd.nextInt(256),
          rnd.nextInt(256),
          rnd.nextInt(256),
          255,
        ],
      ]);
      final free = encodeIdJpeg(rgba, 354, 472, dpi: 300)!;
      expect(free.sublist(6, 10), 'JFIF'.codeUnits);
      expect(free[13], 1, reason: '단위 = 인치');
      expect((free[14] << 8 | free[15], free[16] << 8 | free[17]), (300, 300));
      expect(img.decodeJpg(free)!.width, 354);
      final small = encodeIdJpeg(rgba, 354, 472, dpi: 600, maxKb: 200)!;
      expect(small.length, lessThanOrEqualTo(200 * 1024));
      expect(small.length, greaterThan(170 * 1024), reason: '괜히 더 낮추지 않는다');
      expect(encodeIdJpeg(rgba, 354, 472, dpi: 300, maxKb: 5), isNull);
    });

    test('인화용: 눕혀 놓아도 그림이 뒤집히지 않는다', () {
      const sheet = IdSheet(
        width: 5,
        height: 4,
        cellWidth: 3,
        cellHeight: 2,
        turned: true,
        cells: [(left: 1, top: 1)],
      );
      // 2×3 그림: 0 1 / 2 3 / 4 5
      final src = Uint8List.fromList([
        for (var i = 0; i < 6; i++) ...[i, i, i, 255],
      ]);
      final out = printSheet(sheet, src, 2, 3);
      int at(int x, int y) => out.rgba[(y * 5 + x) * 4];
      // 시계 방향으로 눕히면 4 2 0 / 5 3 1
      expect([for (var x = 1; x < 4; x++) at(x, 1)], [4, 2, 0]);
      expect([for (var x = 1; x < 4; x++) at(x, 2)], [5, 3, 1]);
      expect(at(0, 0), 255, reason: '나머지는 흰 종이');
    });
  });

  group('만들기', () {
    testWidgets('올림머리: 이력서는 묶은 머리까지 들어오고, 여권은 규정대로 정수리 기준', (tester) async {
      await tester.runAsync(() async {
        final plain = _mask();
        final bun = Uint8List.fromList(plain.values);
        final n = plain.width;
        // 사진 꼭대기 가까이까지 가운데 기둥(묶은 머리)으로 채운다.
        for (var y = n ~/ 25; y < n ~/ 4; y++) {
          for (var x = n * 4 ~/ 10; x < n * 6 ~/ 10; x++) {
            bun[y * n + x] = 255;
          }
        }
        final s = (await maker(mask: PersonMask(n, n, bun)).open(file))!;
        expect(s.head.hairTop, lessThan(s.head.crownY - 30));
        for (final b in [IdBackdrop.white, IdBackdrop.original]) {
          expect(
            s.autoCrop(_spec('resume_3x4'), b).top,
            lessThanOrEqualTo(s.head.hairTop),
            reason: b.name,
          );
        }
        expect(
          s.autoCrop(_spec('passport'), IdBackdrop.white).headMm(s.head, _spec('passport')),
          closeTo(34, 0.1),
        );
      });
    });

    testWidgets('사람 가르기가 끝나지 않아도 정한 시간 뒤에는 배경 바꾸기 없이 열린다', (tester) async {
      await tester.runAsync(() async {
        final s = await maker(segmenter: _StuckSegmenter())
            .open(file)
            .timeout(const Duration(seconds: 20));
        expect(s, isNotNull);
        expect(s!.mask, isNull);
      });
    });

    testWidgets('얼굴·머리 자리를 찾는다: 턱·정수리·정면', (tester) async {
      await tester.runAsync(() async {
        final s = (await maker(mask: _mask()).open(file))!;
        expect(s.head.chinY, closeTo(450, 2));
        expect(s.head.crownY, closeTo(150, 5));
        expect(s.head.centerX, closeTo(300, 1));
        expect(s.turn, lessThan(2));
        expect(s.cutAtTop, isFalse);
        final turned = (await maker(mask: _mask(), face: const _Face(nose: 335)).open(file))!;
        expect(turned.turn, greaterThan(maxYaw), reason: '코가 옆으로 쏠리면 돌아간 고개');
      });
    });

    testWidgets('이력서: 규격 픽셀 그대로, 고른 배경색, 머리 길이 25mm', (tester) async {
      await tester.runAsync(() async {
        final media = FakeMediaLibrary();
        final m = maker(mask: _mask(), media: media);
        final s = (await m.open(file))!;
        final spec = _spec('resume_3x4');
        final crop = s.autoCrop(spec, IdBackdrop.sky);
        expect(crop.headMm(s.head, spec), closeTo(25, 0.2));
        final r = await m.save(
          s,
          spec,
          crop,
          backdrop: IdBackdrop.sky,
          dpi: 300,
          maxKb: 0,
          retouch: 0,
          sheet: false,
          toLibrary: true,
          album: 'a',
        ) as IdSaved;
        expect(r.inLibrary, isTrue);
        final out = img.decodeJpg(File(r.path).readAsBytesSync())!;
        expect((out.width, out.height), (354, 472));
        final c = out.getPixel(8, 8);
        expect((c.r - 0xCF).abs() + (c.g - 0xE3).abs() + (c.b - 0xF5).abs(), lessThan(9));
        expect(media.saved.single, r.path);
      });
    });

    test('저장용은 바탕을 안 깔아 덜 그려진 칸이 드러난다, 미리보기는 깐다', () async {
      const head = IdHead(crownY: 40, chinY: 100, centerX: 100);
      const s = IdSubject(path: 'x', width: 200, height: 200, head: head, turn: 0, mask: null);
      Future<bool> holes({required bool fill}) async {
        // 아무것도 안 그려진 사진.
        final blank = ui.PictureRecorder();
        ui.Canvas(blank);
        final empty = await blank.endRecording().toImage(200, 200);
        final rec = ui.PictureRecorder();
        paintIdPhoto(
          ui.Canvas(rec),
          const ui.Size(100, 100),
          empty,
          s,
          const IdCrop(50, 50, 100, 100),
          IdBackdrop.white,
          fill: fill,
        );
        final out = await rec.endRecording().toImage(100, 100);
        return hasHoles((await out.toByteData())!.buffer.asUint8List());
      }

      expect(await holes(fill: false), isTrue);
      expect(await holes(fill: true), isFalse);
    });

    testWidgets('여권: 배경·보정을 골라 뒀어도 손대지 않는다', (tester) async {
      await tester.runAsync(() async {
        final m = maker(mask: _mask());
        final s = (await m.open(file))!;
        final spec = _spec('passport');
        final crop = s.autoCrop(spec, IdBackdrop.white);
        final r = await m.save(
          s,
          spec,
          crop,
          backdrop: IdBackdrop.white,
          dpi: 300,
          maxKb: 0,
          retouch: 60,
          sheet: false,
          toLibrary: false,
          album: 'a',
        ) as IdSaved;
        final out = img.decodeJpg(File(r.path).readAsBytesSync())!;
        expect((out.width, out.height), (413, 531));
        final c = out.getPixel(6, 6);
        expect((c.r - 150).abs() + (c.g - 160).abs() + (c.b - 150).abs(), lessThan(9));
        expect(dir.listSync(recursive: true).where((f) => f.path.contains('retouch')), isEmpty);
        // 회녹색 벽은 흰 배경이 아니라고 알린다.
        final bg = await m.background(s, crop);
        expect(
          checkIdPhoto(spec, crop: crop, head: s.head, dpi: 300, background: bg),
          contains(IdPhotoIssue.backgroundNotWhite),
        );
      });
    });

    testWidgets('피부 보정은 사진과 세기마다 한 번만 굽고, 지워졌거나 실패했으면 다시 굽는다', (tester) async {
      await tester.runAsync(() async {
        final m = maker();
        final two = await Future.wait([m.retouched(file, 30), m.retouched(file, 30)]);
        expect(two.toSet(), hasLength(1));
        await m.retouched(file, 60);
        await m.retouched(file, 30);
        expect(baked, hasLength(2));
        File(two.first).deleteSync();
        expect(File(await m.retouched(file, 30)).existsSync(), isTrue);
        expect(baked, hasLength(3));
        final other = File(file).copySync('${dir.path}/b.png').path;
        expect(await m.retouched(other, 30), isNot(two.first), reason: '다른 사람 사진과 섞이지 않게');
        exportFails = true;
        await expectLater(m.retouched(other, 60), throwsStateError);
        exportFails = false;
        expect(File(await m.retouched(other, 60)).existsSync(), isTrue);
        expect(await m.retouched(file, 0), file);
      });
    });

    testWidgets('머리가 사진 위에서 잘렸으면 위를 채우지 않는다', (tester) async {
      await tester.runAsync(() async {
        final full = Uint8List(64 * 64)..fillRange(0, 64 * 64, 255);
        final s = (await maker(mask: PersonMask(64, 64, full)).open(file))!;
        expect(s.cutAtTop, isTrue);
        // 정수리가 사진 끝에 닿은 사람: 안 잘렸으면 위를 채우고, 잘렸으면 사진 안에서만.
        IdSubject near({required bool cut}) => IdSubject(
          path: file,
          width: 1600,
          height: 1400,
          head: const IdHead(crownY: 5, chinY: 505, centerX: 800),
          turn: 0,
          mask: _mask(),
          cutAtTop: cut,
        );
        final spec = _spec('resume_3x4');
        expect(near(cut: false).autoCrop(spec, IdBackdrop.white).top, lessThan(0));
        expect(near(cut: true).autoCrop(spec, IdBackdrop.white).top, greaterThanOrEqualTo(0));
        expect(near(cut: false).autoCrop(spec, IdBackdrop.original).top, greaterThanOrEqualTo(0));
      });
    });

    testWidgets('사람을 못 가르는 기기: 배경은 그대로 두고 사진 안에서만 자른다', (tester) async {
      await tester.runAsync(() async {
        final s = (await maker().open(file))!;
        final c = s.autoCrop(_spec('resume_3x4'), IdBackdrop.white);
        expect(c.inside(_w.toDouble(), _h.toDouble()), isTrue);
      });
    });
  });

  group('화면', () {
    TestApp app({
      PersonMask? mask,
      List<AiHistoryEntry> history = const [],
      FakeAiApi? ai,
      _Face face = const _Face(),
      int? birthYear,
    }) => TestApp(
      settings: AppSettings(onboardingDone: true, birthYear: birthYear),
      faceLocator: face,
      aiApi: ai,
      history: history,
      extraPrefs: {galleryPromptedKey: true},
      extraOverrides: [
        personSegmenterProvider.overrideWithValue(_Segmenter(mask)),
        idPhotoMakerProvider.overrideWith((ref) => maker(mask: mask, face: face)),
      ],
    )..systemPickResult = file;

    /// 파일·Isolate 일이 끝날 때까지 진짜 시간을 흘린다.
    Future<void> work(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
    }

    /// 기다리는 동안 동그라미가 계속 돌아서 홈을 먼저 띄우고 옮겨 간다.
    Future<void> openEdit(WidgetTester tester, TestApp a, String spec) async {
      await a.pump(tester);
      a.router.go(Routes.idPhotoWith(spec: spec, source: file));
      await tester.pump();
    }

    bool ready() => find.byKey(const ValueKey('idPhoto.preview')).evaluate().isNotEmpty;

    testWidgets('홈 → 증명사진 → 용도 → 사진 고르기 → 맞추기', (tester) async {
      await app(mask: _mask()).pump(tester);
      await tester.tap(find.byKey(const ValueKey('home.go.idPhoto')));
      await tester.pumpAndSettle();
      expect(find.byType(IdPhotoPage), findsOneWidget);
      expect(find.byKey(const ValueKey('idPhoto.ai')), findsNothing, reason: 'AI 서버 없는 빌드');
      await tester.tap(find.byKey(const ValueKey('idPhoto.spec.resume_3x4')));
      await tester.pump();
      await work(tester, ready);
      expect(find.byKey(const ValueKey('idPhoto.backdrop.sky')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('idPhoto.swatch.sky'))).width,
        greaterThan(12),
        reason: '배경색 동그라미가 보인다',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('여권에는 배경·보정이 아예 없고, 규격 검사와 이유가 보인다', (tester) async {
      // 목록 아래까지 한 번에 다 만들어지게 긴 화면으로.
      final a = app(mask: _mask());
      await openEdit(tester, a, 'passport');
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await work(tester, ready);
      await work(tester, () => find.text(en.idPhotoIssueBackground).evaluate().isNotEmpty);
      expect(find.byKey(const ValueKey('idPhoto.kb.0')), findsOneWidget, reason: '맨 아래 줄까지 보임');
      expect(find.byKey(const ValueKey('idPhoto.backdrop.white')), findsNothing);
      expect(find.byKey(const ValueKey('idPhoto.retouch.30')), findsNothing);
      expect(find.text(en.idPhotoOkHead), findsOneWidget);
      expect(find.text(en.idPhotoOkFacing), findsOneWidget);
    });

    testWidgets('이력서를 보다가 여권으로 옮기면 화면도 여권으로 바뀐다 (배경 고르기가 남지 않는다)', (tester) async {
      final a = app(mask: _mask());
      await openEdit(tester, a, 'resume_3x4');
      await work(tester, ready);
      expect(find.byKey(const ValueKey('idPhoto.backdrop.sky')), findsOneWidget);
      a.router.go(Routes.idPhotoWith(spec: 'passport', source: file));
      await tester.pump();
      await work(tester, ready);
      expect(find.byKey(const ValueKey('idPhoto.backdrop.sky')), findsNothing);
    });

    testWidgets('배경을 못 가르면 고르기 대신 까닭을 말한다', (tester) async {
      await openEdit(tester, app(), 'resume_3x4');
      await work(tester, ready);
      expect(find.byKey(const ValueKey('idPhoto.backdrop.white')), findsNothing);
      expect(find.text(en.idPhotoNoBackdrop), findsOneWidget);
    });

    testWidgets('원본이 작으면 고화질을 못 고른다', (tester) async {
      await openEdit(tester, app(mask: _mask()), 'resume_3x4');
      await work(tester, ready);
      final high = find.byKey(const ValueKey('idPhoto.dpi.600'));
      await tester.scrollUntilVisible(high, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<ChoiceChip>(high).onSelected, isNull);
    });

    testWidgets('사진을 위아래로 끌면 화면이 아니라 얼굴 자리가 옮겨진다', (tester) async {
      await openEdit(tester, app(mask: _mask()), 'passport');
      await work(tester, ready);
      final photo = find.byKey(const ValueKey('idPhoto.preview'));
      final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(list.maxScrollExtent, greaterThan(0));
      CustomPainter look() => tester
          .widget<CustomPaint>(find.descendant(of: photo, matching: find.byType(CustomPaint)).first)
          .painter!;
      final before = look();
      final g = await tester.startGesture(tester.getCenter(photo));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, -4));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(list.pixels, 0);
      expect(look().shouldRepaint(before), isTrue, reason: '자를 칸이 옮겨졌다');
      await g.up();
      await tester.pump();
      // 사진 밖을 끌면 그대로 넘어간다.
      await tester.drag(find.text(en.idPhotoMoveHint), const Offset(0, -120));
      await tester.pump();
      expect(list.pixels, greaterThan(0));
    });

    testWidgets('저장하면 크기를 알려 준다', (tester) async {
      await openEdit(tester, app(mask: _mask()), 'resume_3x4');
      await work(tester, ready);
      await tester.tap(find.byKey(const ValueKey('idPhoto.save')));
      await tester.pump();
      await work(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(find.textContaining('KB'), findsWidgets);
      final saved = dir.listSync(recursive: true).where((f) => f.path.endsWith('.jpg'));
      expect(saved, hasLength(1));
    });

    testWidgets('얼굴이 없으면 이유와 다른 사진 버튼', (tester) async {
      await openEdit(tester, TestApp(extraPrefs: {galleryPromptedKey: true}), 'resume_3x4');
      await work(tester, () => find.text(en.idPhotoNoFace).evaluate().isNotEmpty);
      expect(find.text(en.idPhotoPickAnother), findsOneWidget);
    });

    testWidgets('AI 서버가 있으면 AI 스튜디오 카드가 이력서 묶음에만 있다', (tester) async {
      await app(ai: FakeAiApi()).pump(tester, location: Routes.idPhoto);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('idPhoto.ai')), findsOneWidget);
      final ai = tester.getTopLeft(find.byKey(const ValueKey('idPhoto.ai')));
      final official = find.text(en.idPhotoOfficialTitle);
      await tester.scrollUntilVisible(official, 100, scrollable: find.byType(Scrollable).first);
      expect(ai.dy, lessThan(tester.getTopLeft(official).dy + 400));
    });

    testWidgets('AI 정장 결과에서 증명사진 크기로 바로 간다 (다른 템플릿엔 버튼 없음)', (tester) async {
      AiHistoryEntry entry(String id, String t) => AiHistoryEntry(
        jobId: id,
        template: t,
        createdAt: DateTime.utc(2026),
        paths: [file],
        status: 'done',
      );
      final a = app(
        mask: _mask(),
        ai: FakeAiApi(),
        history: [entry('j1', idPhotoAiTemplate), entry('j2', 'studio_profile')],
      );
      await a.pump(tester, location: Routes.aiResultWith('j2'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai.toIdPhoto')), findsNothing);
      a.router.go(Routes.aiResultWith('j1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai.toIdPhoto')));
      await tester.pump();
      await work(tester, () => find.byType(IdPhotoEditPage).evaluate().isNotEmpty);
      // AI 가 만든 배경을 흰색으로 덮지 않고, 또 만들자고 권하지도 않는다.
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await work(tester, ready);
      expect(
        tester.widget<ChoiceChip>(find.byKey(const ValueKey('idPhoto.backdrop.original'))).selected,
        isTrue,
      );
      expect(find.byKey(const ValueKey('idPhoto.aiMake')), findsNothing);
    });

    testWidgets('고개가 기운 이력서 사진: 이미지 생성하기 → 사진·말이 채워진 만들기 화면 → 고른 크기가 결과까지 따라간다', (tester) async {
      final api = FakeAiApi();
      final a = app(mask: _mask(), ai: api, face: const _Face(nose: 335));
      await openEdit(tester, a, 'profile');
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await work(tester, ready);
      expect(find.text(en.idPhotoAiTilted), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('idPhoto.aiMake')));
      await tester.pumpAndSettle();

      final box = tester.widget<TextField>(find.byKey(const ValueKey('ai.prompt')));
      expect(box.controller!.text, 'navy suit, white background, neatly tidied hair, soft smile');
      expect(find.text(en.aiSlotAddButton), findsNothing, reason: '사진이 이미 들어 있다');
      await tester.tap(find.byKey(const ValueKey('ai.option.aiOptBackdropSky')));
      await tester.pumpAndSettle();
      await a.container.read(aiConsentProvider.notifier).set(on: true);
      await tester.tap(find.text(en.aiGenerateButton));
      await work(tester, () => api.created.isNotEmpty);
      final sent = api.created.single;
      expect(sent.template, idPhotoAiTemplate);
      expect(sent.prompt, 'navy suit, sky blue background, neatly tidied hair, soft smile');
      expect(sent.images, hasLength(1));
      await work(tester, () => a.router.state.matchedLocation == Routes.ai);
      final turn = a.container.read(aiThreadProvider).single;
      expect(turn.idSpec, 'profile', reason: '고른 크기가 대화 칸까지 따라간다');
      api
        ..status = 'done'
        ..results = 1;
      final button = find.byKey(ValueKey('ai.turn.idPhoto.${turn.id}'));
      await work(tester, () => button.evaluate().isNotEmpty);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await work(tester, () => find.byType(IdPhotoEditPage).evaluate().isNotEmpty);
      expect(a.router.state.uri.queryParameters['spec'], 'profile');
    });

    testWidgets('정면 사진에는 기울었다고 하지 않는다', (tester) async {
      await openEdit(tester, app(mask: _mask(), ai: FakeAiApi()), 'resume_3x4');
      await tester.binding.setSurfaceSize(const Size(400, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await work(tester, ready);
      expect(find.text(en.idPhotoAiOffer), findsOneWidget);
      expect(find.text(en.idPhotoAiTilted), findsNothing);
    });

    for (final (name, spec, birth, ai) in [
      ('여권 (접수처가 AI 사진을 안 받는다)', 'passport', 1998, true),
      ('AI 서버 없는 빌드', 'resume_3x4', 1998, false),
    ]) {
      testWidgets('이미지 생성하기가 없다: $name', (tester) async {
        final a = app(
          mask: _mask(),
          ai: ai ? FakeAiApi() : null,
          birthYear: birth,
          face: const _Face(nose: 335),
        );
        await openEdit(tester, a, spec);
        await tester.binding.setSurfaceSize(const Size(400, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await work(tester, ready);
        expect(find.byKey(const ValueKey('idPhoto.aiMake')), findsNothing);
      });
    }

    testWidgets('AI 스튜디오 카드: 사진을 고르면 바로 만들기 화면', (tester) async {
      final a = app(ai: FakeAiApi());
      await a.pump(tester, location: Routes.idPhoto);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('idPhoto.ai')));
      await tester.pumpAndSettle();
      final page = tester.widget<AiTemplatePage>(find.byType(AiTemplatePage));
      expect((page.photo, page.idSpec), (file, idPhotoAiSpec));
    });
  });
}
