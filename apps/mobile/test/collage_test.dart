import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/collage/collage_page.dart';
import 'package:beautychange/features/collage/collage_stage.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_collage.dart';
import 'support/test_app.dart';

void main() {
  late FakeMaker maker;
  setUp(() => maker = FakeMaker());

  TestApp app({FakePermissionGateway? permissions}) => TestApp(
    extraPrefs: {galleryPromptedKey: true},
    permissions: permissions,
    extraOverrides: [collageMakerProvider.overrideWithValue(maker)],
  );

  Collage now(WidgetTester tester) =>
      tester.widget<CollageStage>(find.byType(CollageStage)).collage;
  List<String?> paths(WidgetTester tester) => [for (final p in now(tester).photos) p?.path];
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<TestApp> open(WidgetTester tester, int n, {TestApp? with_}) async {
    final a = with_ ?? app();
    await a.pump(
      tester,
      location: Routes.collageWith([for (var i = 0; i < n; i++) '/fake/$i.jpg']),
    );
    return a;
  }

  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k));
    await tester.tap(key(k));
    await tester.pumpAndSettle();
  }

  bool canSave(WidgetTester tester) =>
      tester.widget<BcSaveButton>(key('collage.save')).onPressed != null;

  testWidgets('홈에서 누르면 아홉 장까지 고르고, 고른 장수에 맞는 틀로 바로 놓인다', (tester) async {
    final a = app()..systemPicksResult = ['/fake/a.jpg', '/fake/b.jpg', '/fake/c.jpg'];
    await a.pump(tester);
    await tap(tester, 'home.go.collage');
    expect(a.systemPickMax, collageMaxPhotos);
    expect(find.byType(CollagePage), findsOneWidget);
    expect(paths(tester), ['/fake/a.jpg', '/fake/b.jpg', '/fake/c.jpg']);
    expect(canSave(tester), isTrue);
  });

  testWidgets('고르다 그만두면 홈에 그대로 있는다', (tester) async {
    final a = app()..systemPicksResult = [];
    await a.pump(tester);
    await tap(tester, 'home.go.collage');
    expect(find.byType(CollagePage), findsNothing);
  });

  testWidgets('한 장만 골랐으면 빈 칸이 남고, 빈 칸을 채워야 저장할 수 있다', (tester) async {
    final a = await open(tester, 1);
    expect(paths(tester), ['/fake/0.jpg', null]);
    expect(canSave(tester), isFalse);
    a.systemPickResult = '/fake/x.jpg';
    await tap(tester, 'collage.cell.1');
    expect(paths(tester), ['/fake/0.jpg', '/fake/x.jpg']);
    expect(canSave(tester), isTrue);
  });

  testWidgets('빈 칸 여럿: 누른 칸부터 채운다', (tester) async {
    final a = await open(tester, 2);
    await tap(tester, 'collage.group.4');
    await tap(tester, 'collage.layout.four_square');
    a.systemPicksResult = ['/fake/x.jpg', '/fake/y.jpg', '/fake/z.jpg'];
    await tap(tester, 'collage.cell.3');
    expect(a.systemPickMax, 2);
    expect(paths(tester), ['/fake/0.jpg', '/fake/1.jpg', '/fake/y.jpg', '/fake/x.jpg']);
  });

  testWidgets('작은 틀로 갔다 돌아와도 사진이 그대로 있다', (tester) async {
    await open(tester, 4);
    await tap(tester, 'collage.group.2');
    await tap(tester, 'collage.layout.two_side');
    expect(paths(tester), ['/fake/0.jpg', '/fake/1.jpg']);
    await tap(tester, 'collage.group.4');
    await tap(tester, 'collage.layout.four_mid');
    expect(paths(tester), [for (var i = 0; i < 4; i++) '/fake/$i.jpg']);
  });

  testWidgets('얼굴을 찾으면 그 자리가 칸 가운데로, 이미 손댄 사진은 안 건드린다', (tester) async {
    maker.focusAt['/fake/0.jpg'] = (x: 0.4, y: 0.2);
    await open(tester, 2);
    expect(now(tester).photos[0]!.cy, 0.2);
    expect(now(tester).photos[1]!.cy, 0.5);
  });

  testWidgets('사진을 밀면 자리가 바뀌고, 두 번 누르면 처음 자리로', (tester) async {
    await open(tester, 2);
    await tester.drag(key('collage.cell.0'), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(now(tester).photos[0]!.cx, lessThan(0.5));
    expect(now(tester).photos[1]!.cx, 0.5);
    final at = tester.getCenter(key('collage.cell.0'));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(now(tester).photos[0]!.cx, 0.5);
  });

  testWidgets('두 손가락으로 벌리면 커진다', (tester) async {
    await open(tester, 2);
    final c = tester.getCenter(key('collage.cell.0'));
    final a = await tester.startGesture(c - const Offset(20, 0));
    final b = await tester.startGesture(c + const Offset(20, 0), pointer: 9);
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-8, 0));
      await b.moveBy(const Offset(8, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(now(tester).photos[0]!.zoom, greaterThan(1.3));
  });

  testWidgets('길게 눌러 다른 칸으로 끌면 두 사진이 바뀐다. 종이 밖에 놓으면 그대로', (tester) async {
    await open(tester, 2);
    Future<void> carry(Offset by) async {
      final g = await tester.startGesture(tester.getCenter(key('collage.cell.0')));
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveBy(by);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    await carry(const Offset(0, 700));
    expect(paths(tester), ['/fake/0.jpg', '/fake/1.jpg']);
    await carry(tester.getCenter(key('collage.cell.1')) - tester.getCenter(key('collage.cell.0')));
    expect(paths(tester), ['/fake/1.jpg', '/fake/0.jpg']);
  });

  testWidgets('손잡이를 끌면 칸 크기가 바뀐다. 손잡이는 틀 탭에서만 보인다', (tester) async {
    await open(tester, 2);
    final before = tester.getSize(key('collage.cell.0')).width;
    await tester.drag(key('collage.divider.0'), const Offset(50, 0));
    await tester.pumpAndSettle();
    // 끌기로 알아채는 거리(18)만큼은 덜 움직일 수 있다.
    expect(tester.getSize(key('collage.cell.0')).width - before, inInclusiveRange(30, 51));
    await tap(tester, 'collage.tab.paper');
    expect(key('collage.divider.0'), findsNothing);
  });

  testWidgets('비율·바탕색·모서리. 네컷은 비율 탭이 없고 아래 글자를 고친다', (tester) async {
    await open(tester, 4);
    await tap(tester, 'collage.tab.ratio');
    await tap(tester, 'collage.ratio.1_1');
    expect(now(tester).paperAspect, 1);
    await tap(tester, 'collage.tab.paper');
    await tap(tester, 'editor.swatch.${collagePapers[1]}');
    expect(now(tester).paper, collagePapers[1]);
    expect(key('collage.footer'), findsNothing);
    await tap(tester, 'collage.tab.ratio');
    await tap(tester, 'collage.tab.layout');
    await tap(tester, 'collage.group.0');
    await tap(tester, 'collage.layout.strip_four');
    expect(key('collage.tab.ratio'), findsNothing);
    expect(now(tester).footer, matches(r'^\d{4}\.\d\d\.\d\d$'));
    await tap(tester, 'collage.tab.paper');
    await tap(tester, 'collage.footer');
    await tester.enterText(key('collage.footer.field'), '  우리 셋  ');
    await tap(tester, 'collage.footer.done');
    expect(now(tester).footer, '우리 셋');
  });

  group('필터', () {
    final free = builtInFilters.firstWhere((f) => !f.isPro).id;
    final pro = builtInFilters.firstWhere((f) => f.isPro).id;

    testWidgets('필터 탭은 모든 사진에, 사진을 고르면 그 사진에만', (tester) async {
      await open(tester, 2);
      await tap(tester, 'collage.tab.filter');
      await tap(tester, 'editor.filter.$free');
      expect(now(tester).photos.map((p) => p!.filter), [free, free]);
      await tap(tester, 'collage.cell.1');
      await tap(tester, 'editor.filter.none');
      expect(now(tester).photos.map((p) => p!.filter), [free, null]);
    });

    testWidgets('PRO 필터를 입히고 저장하면 고르게 한다: 빼고 저장 / PRO 보기', (tester) async {
      final a = await open(tester, 2);
      await tap(tester, 'collage.tab.filter');
      await tester.scrollUntilVisible(
        key('editor.filter.$pro'),
        120,
        scrollable: find.descendant(of: key('editor.filters'), matching: find.byType(Scrollable)),
      );
      await tap(tester, 'editor.filter.$pro');
      await tap(tester, 'collage.save');
      expect(find.text(en.exportProTitle), findsOneWidget);
      expect(maker.rendered, isEmpty);
      await tester.tap(find.text(en.exportWithoutProButton));
      await tester.pumpAndSettle();
      expect(maker.rendered.single.photos.map((p) => p!.filter), [null, null]);
      expect(a.media.saved, hasLength(1));
      await tester.tap(find.text(en.collageLeaveStay));
      await tester.pumpAndSettle();
      await tap(tester, 'collage.save');
      await tester.tap(find.text(en.exportSeeProButton));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallPage), findsOneWidget);
    });
  });

  testWidgets('저장하면 앨범에 넣고, 그 뒤로는 묻지 않고 나간다', (tester) async {
    final a = await open(tester, 3);
    await tap(tester, 'collage.group.3');
    await tap(tester, 'collage.layout.three_stack');
    await tap(tester, 'collage.save');
    expect(a.media.saved, hasLength(1));
    expect(a.analytics.named('collage_save'), [
      {'layout': 'three_stack', 'photos': 3, 'saved': true},
    ]);
    await tester.tap(find.text(en.collageLeaveStay));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(en.commonClose));
    await tester.pumpAndSettle();
    expect(find.byType(CollagePage), findsNothing);
  });

  testWidgets('앨범에 못 넣으면 저장했다고 하지 않는다', (tester) async {
    final a = app(
      permissions: FakePermissionGateway(
        states: {PermissionKind.photosAdd: PermissionState.denied},
        grantOnRequest: false,
      ),
    );
    await open(tester, 2, with_: a);
    await tap(tester, 'collage.save');
    expect(find.text(en.exportDoneTitle), findsNothing);
  });

  testWidgets('만들기가 실패하면 알리고 콜라주는 그대로', (tester) async {
    maker.fail = true;
    final a = await open(tester, 2);
    await tap(tester, 'collage.save');
    expect(find.text(en.collageSaveFailed), findsOneWidget);
    expect(a.media.saved, isEmpty);
    expect(canSave(tester), isTrue);
  });

  testWidgets('손댄 뒤 나가려 하면 한 번 묻고, 안 댔으면 그냥 나간다', (tester) async {
    await open(tester, 2);
    await tester.tap(find.byTooltip(en.commonClose));
    await tester.pumpAndSettle();
    expect(find.byType(CollagePage), findsNothing);
  });

  testWidgets('손댔으면 닫기·시스템 뒤로 모두 묻는다', (tester) async {
    await open(tester, 2);
    await tester.drag(key('collage.cell.0'), const Offset(60, 0));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(en.collageLeaveTitle), findsOneWidget);
    await tester.tap(find.text(en.collageLeaveStay));
    await tester.pumpAndSettle();
    expect(find.byType(CollagePage), findsOneWidget);
    await tester.tap(find.byTooltip(en.commonClose));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.collageLeaveGo));
    await tester.pumpAndSettle();
    expect(find.byType(CollagePage), findsNothing);
  });

  testWidgets('꾸미기를 누르면 만든 한 장이 꾸미기가 펼쳐진 편집기로 간다', (tester) async {
    await open(tester, 2);
    await tap(tester, 'collage.decor');
    final page = tester.widget<EditorPage>(find.byType(EditorPage));
    expect(page.sourcePath, '/fake/collage.jpg');
    expect(page.category, ToolCategory.decor);
  });

  testWidgets('사진 한 장 고치기: 바꾸기·돌리기·뒤집기·빼기', (tester) async {
    final a = await open(tester, 2);
    await tap(tester, 'collage.cell.0');
    await tap(tester, 'collage.cell.turn');
    expect(now(tester).photos[0]!.turns, 1);
    await tap(tester, 'collage.cell.flip');
    expect(now(tester).photos[0]!.flip, isTrue);
    a.systemPickResult = '/fake/new.jpg';
    await tap(tester, 'collage.cell.replace');
    expect(paths(tester), ['/fake/new.jpg', '/fake/1.jpg']);
    await tap(tester, 'collage.cell.remove');
    expect(paths(tester), [null, '/fake/1.jpg']);
    expect(canSave(tester), isFalse);
  });

  testWidgets('열 수 없는 사진은 칸에서 빼고 알린다 (나머지는 그대로)', (tester) async {
    maker.broken.add('/fake/1.jpg');
    await open(tester, 3);
    expect(paths(tester), ['/fake/0.jpg', null, '/fake/2.jpg']);
    expect(find.text(en.errorDecode), findsOneWidget);
  });

  testWidgets('자리를 밀 때마다 사진을 다시 풀지 않는다', (tester) async {
    await open(tester, 2);
    final before = maker.pictures;
    await tester.drag(key('collage.cell.0'), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(maker.pictures, before);
  });

  group('저장 (진짜 그리기)', () {
    late Directory dir;
    late CollageMaker real;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('collage');
      real = CollageMaker(
        exporter: DartExporter(),
        faces: FaceStore(const NoFaceLocator()),
        dirs: () async => AppDirs(dir),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// 왼쪽 반 빨강, 오른쪽 반 파랑.
    String photo(String name, {int w = 200, int h = 200}) {
      final i = img.Image(width: w, height: h);
      for (final p in i) {
        final red = p.x < w / 2;
        p.setRgb(red ? 230 : 20, 20, red ? 20 : 230);
      }
      final f = File('${dir.path}/$name.png')..writeAsBytesSync(img.encodePng(i));
      return f.path;
    }

    img.Image read(String path) => img.decodeJpg(Uint8List.fromList(File(path).readAsBytesSync()))!;

    testWidgets('모든 틀이 어떤 크기에서도 저장된다 (칸 경계가 소수 픽셀이어도)', (tester) async {
      await tester.runAsync(() async {
        final path = photo('a');
        for (final (i, l) in builtInCollages.indexed) {
          final c = Collage.start(
            l,
            photos: [for (var n = 0; n < l.photos; n++) CollagePhoto(path: path)],
            aspect: 4 / 5,
            paper: '#FFFFFF',
            footer: '2026.12.25',
          );
          final out = read(await real.render(c, longEdge: 301 + i));
          expect(out.height, 301 + i, reason: l.id);
          expect(out.width / out.height, closeTo(c.paperAspect, 0.01), reason: l.id);
        }
      });
    });

    testWidgets('바탕색·칸 자리·뒤집기·돌리기가 저장에 그대로', (tester) async {
      await tester.runAsync(() async {
        final path = photo('a');
        final c = Collage.start(
          builtInCollages.firstWhere((l) => l.id == 'two_side'),
          photos: [
            CollagePhoto(path: path),
            CollagePhoto(path: path).flipped(),
          ],
          aspect: 2,
          paper: '#FFE9A8',
        ).copyWith(margin: 100, gap: 0);
        final out = read(await real.render(c, longEdge: 600));
        String at(img.Image i, int x, int y) {
          final p = i.getPixel(x, y);
          if (p.r > 200 && p.g > 200) return '종이';
          return p.r > p.b ? '빨강' : '파랑';
        }

        expect(at(out, 10, 150), '종이');
        // 왼쪽 칸: 빨강|파랑, 오른쪽 칸(뒤집음): 파랑|빨강.
        expect(
          [
            for (final x in [90, 250, 350, 510]) at(out, x, 150),
          ],
          ['빨강', '파랑', '파랑', '빨강'],
        );
        final turned = read(
          await real.render(c.withPhoto(0, CollagePhoto(path: path).turned()), longEdge: 600),
        );
        // 시계 방향 90°: 왼쪽(빨강)이 위로.
        expect([at(turned, 170, 60), at(turned, 170, 240)], ['빨강', '파랑']);
      });
    });

    test('네컷은 무료 상한(2048)이어도 폭이 1080 은 된다. 보통 비율은 상한 그대로', () {
      Collage of(String id) => Collage.start(
        builtInCollages.firstWhere((l) => l.id == id),
        photos: const [],
        aspect: 4 / 5,
        paper: '#FFFFFF',
      );
      final strip = of('strip_four');
      expect(CollageMaker.sizeOf(strip, CollageMaker.saveEdge(strip, 2048)).w, 1080);
      expect(CollageMaker.saveEdge(of('four_square'), 2048), 2048);
      expect(CollageMaker.saveEdge(strip, null), DartExporter.maxLongEdge);
    });
  });
}
