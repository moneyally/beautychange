import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

TestApp _app({PermissionState photos = PermissionState.granted, int count = 5}) => TestApp(
  permissions: FakePermissionGateway(
    states: {
      PermissionKind.camera: PermissionState.granted,
      PermissionKind.photosAdd: PermissionState.notRequired,
      PermissionKind.photosFull: photos,
    },
  ),
  gallery: FakePhotoGallery(count: count),
);

final Finder _tiles = find.bySemanticsLabel(RegExp('^Photo from '));

void main() {
  testWidgets('사진 권한이 있으면 왼쪽 아래에 최근 사진을 띄운다', (tester) async {
    final app = _app();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(find.byTooltip(en.cameraRecentPhoto), findsOneWidget);
    expect(app.gallery.pages.first.limit, 1, reason: '버튼에는 한 장만 불러온다');
  });

  testWidgets('최근 사진을 누르면 아래에서 격자가 올라오고 고르면 편집으로 간다', (tester) async {
    final app = _app();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);

    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    expect(find.text(en.galleryTitle), findsOneWidget);
    expect(_tiles, findsNWidgets(5));

    await tester.tap(_tiles.first);
    await tester.pumpAndSettle();
    expect(app.gallery.exported, [FakePhotoGallery.idOf(0)]);
    expect(app.router.state.uri.path, Routes.editor);
    expect(app.camera.closed, isTrue, reason: '편집 화면 뒤에서 카메라를 켜 두지 않는다');
    expect(app.analytics.named('first_edit_start').single['source'], 'gallery');
  });

  testWidgets('편집에서 돌아오면 카메라를 다시 켠다', (tester) async {
    final app = _app();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    await tester.tap(_tiles.first);
    await tester.pumpAndSettle();

    app.router.pop();
    await settle(tester);
    expect(app.router.state.uri.path, Routes.camera);
    expect(app.camera.closed, isFalse);
  });

  testWidgets('끝까지 내리면 다음 사진을 이어서 불러온다', (tester) async {
    final app = _app(count: 150);
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    final first = app.gallery.pages.where((p) => p.limit > 1).toList();
    expect(first.single.offset, 0);

    await tester.fling(find.text(en.galleryTitle), const Offset(0, -400), 1000);
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.drag(_tiles.last, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(app.gallery.pages.where((p) => p.limit > 1).map((p) => p.offset), contains(60));
  });

  testWidgets('선택한 사진만 허용했으면 그 사실을 알린다', (tester) async {
    final app = _app(photos: PermissionState.limited);
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    expect(find.text(en.galleryLimitedNote), findsOneWidget);
  });

  testWidgets('격자에서 앨범에서 고르기를 누르면 시스템 선택기를 연다', (tester) async {
    final app = _app()..systemPickResult = '/fake/system.jpg';
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.galleryAlbumButton));
    await tester.pumpAndSettle();
    expect(app.systemPicks, 1);
    expect(app.router.state.uri.path, Routes.editor);
  });

  testWidgets('권한이 없으면 처음 한 번만 묻고, 나중에를 고르면 시스템 선택기로 간다', (tester) async {
    final app = _app(photos: PermissionState.denied)..systemPickResult = null;
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(find.byTooltip(en.cameraEditFromGallery), findsOneWidget, reason: '권한 없으면 앨범 아이콘');

    await tester.tap(find.byTooltip(en.cameraEditFromGallery));
    await tester.pumpAndSettle();
    expect(find.text(en.permPhotosTitle), findsOneWidget);
    await tester.tap(find.text(en.commonLater));
    await tester.pumpAndSettle();
    expect(app.systemPicks, 1);

    await tester.tap(find.byTooltip(en.cameraEditFromGallery));
    await tester.pumpAndSettle();
    expect(find.text(en.permPhotosTitle), findsNothing, reason: '두 번째부터는 묻지 않는다');
    expect(app.systemPicks, 2);
  });

  testWidgets('처음 물었을 때 허용하면 바로 격자를 연다', (tester) async {
    final app = _app(photos: PermissionState.denied);
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraEditFromGallery));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.permPhotosAllow));
    await tester.pumpAndSettle();
    expect(find.text(en.galleryTitle), findsOneWidget);
    expect(app.systemPicks, 0);
  });

  testWidgets('사진을 못 불러오면 앨범에서 고르라고 안내한다', (tester) async {
    final app = TestApp(
      permissions: FakePermissionGateway(
        states: {
          PermissionKind.camera: PermissionState.granted,
          PermissionKind.photosFull: PermissionState.granted,
        },
      ),
      gallery: FakePhotoGallery(count: 3, failWith: EngineErrorCode.unknown),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(
      find.byTooltip(en.cameraEditFromGallery),
      findsOneWidget,
      reason: '최근 사진을 못 불러오면 앨범 아이콘',
    );
    await tester.tap(find.byTooltip(en.cameraEditFromGallery));
    await tester.pumpAndSettle();
    expect(find.text(en.galleryLoadFailed), findsOneWidget);
  });

  group('사진 고르기는 어디서나 같은 길 (앱 격자, 권한 없으면 시스템 선택기)', () {
    Future<void> pickFirst(WidgetTester tester) async {
      expect(find.text(en.galleryTitle), findsOneWidget, reason: '시스템 선택기가 아니라 앱 격자');
      await tester.tap(_tiles.first);
      await tester.pumpAndSettle();
    }

    testWidgets('빈 편집기 [사진 고르기]', (tester) async {
      final app = _app();
      await app.pump(tester, location: Routes.editor);
      await tester.tap(find.byKey(const ValueKey('editor.pick')));
      await tester.pumpAndSettle();
      await pickFirst(tester);
      expect(app.systemPicks, 0);
      expect(app.router.state.uri.queryParameters['src'], isNotNull);
    });

    testWidgets('작업이 없을 때 [편집 시작]', (tester) async {
      final app = _app();
      await app.pump(tester, location: Routes.projects);
      await tester.tap(find.text(en.homeEditCta));
      await tester.pumpAndSettle();
      await pickFirst(tester);
      expect(app.systemPicks, 0);
      expect(app.router.state.uri.path, Routes.editor);
    });

    testWidgets('온보딩 마지막 [사진 고르기]', (tester) async {
      final app = TestApp(
        settings: const AppSettings(),
        permissions: FakePermissionGateway(
          states: {
            PermissionKind.camera: PermissionState.granted,
            PermissionKind.photosAdd: PermissionState.notRequired,
            PermissionKind.photosFull: PermissionState.granted,
          },
        ),
        gallery: FakePhotoGallery(count: 5),
      );
      await app.pump(tester);
      await tester.tap(find.text(en.onboardingStartButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.onboardingSkip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.onboardingAgeContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.onboardingPickButton));
      await tester.pumpAndSettle();
      await pickFirst(tester);
      expect(app.systemPicks, 0);
      expect(app.router.state.uri.path, Routes.editor);
    });

    testWidgets('권한이 없으면 그곳들도 시스템 선택기로 간다', (tester) async {
      final app = _app(photos: PermissionState.permanentlyDenied)..systemPickResult = '/fake/s.jpg';
      await app.pump(tester, location: Routes.editor);
      await tester.tap(find.byKey(const ValueKey('editor.pick')));
      await tester.pumpAndSettle();
      expect(app.systemPicks, 1);
    });
  });
}
