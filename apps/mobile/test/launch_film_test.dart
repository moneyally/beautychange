import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/home/launch_film.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 출시 기념 창: 내 사진이 생긴 뒤 홈에서 한 번만, 당기거나 눌러서 고르고, 언제든 닫힌다.
void main() {
  setUp(resetGrainTiles);
  late Directory dir;
  setUpAll(() => dir = Directory.systemTemp.createTempSync('launch_film'));
  tearDownAll(() => dir.deleteSync(recursive: true));

  Project mine({bool real = true}) {
    final path = '${dir.path}/${real ? 'a' : 'gone'}.png';
    if (real) {
      final photo = img.fill(img.Image(width: 60, height: 80), color: img.ColorRgb8(180, 120, 90));
      File(path).writeAsBytesSync(img.encodePng(photo));
    }
    final t = DateTime(2026, 12, 25);
    return Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t);
  }

  final film = find.byType(LaunchFilm);
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  TestApp app({List<Project>? projects, AppSettings? settings, bool on = true}) => TestApp(
    launchFilm: on,
    projects: projects ?? [mine()],
    settings: settings ?? const AppSettings(onboardingDone: true, birthYear: 1998),
  );

  testWidgets('내 사진이 있으면 홈에서 뜨고, 닫으면 다시 안 뜬다', (tester) async {
    final a = app();
    await a.pump(tester);
    expect(film, findsNothing, reason: '홈이 먼저 보인다');
    await settle(tester);
    expect(film, findsOneWidget);
    expect(find.text(en.launchFilmPull), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('launch.close')));
    await settle(tester);
    expect(film, findsNothing);
    expect(a.container.read(appSettingsProvider).launchFilmSeen, isTrue);
    expect([for (final e in a.analytics.named('launch_film')) e['action']], ['shown', 'closed']);

    // 다른 탭에 갔다 와도 그대로.
    await tester.tap(find.byKey(ValueKey('tab.${en.tabMy}')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('tab.${en.tabHome}')));
    await settle(tester);
    expect(film, findsNothing);
  });

  testWidgets('사진이 없거나, 껐거나, 이미 봤거나, 사진 파일이 사라졌으면 안 뜬다', (tester) async {
    for (final a in [
      app(projects: const []),
      app(on: false),
      app(settings: const AppSettings(onboardingDone: true, birthYear: 1998, launchFilmSeen: true)),
      app(projects: [mine(real: false)]),
    ]) {
      await a.pump(tester);
      await settle(tester);
      expect(film, findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('다른 화면에 있는 동안은 기다렸다가 홈에 돌아오면 뜬다', (tester) async {
    // 홈 위에 다른 화면이 덮인 채 (홈은 뒤에 살아 있다).
    final a = app();
    await a.pump(tester, location: Routes.settings);
    await settle(tester);
    expect(film, findsNothing);
    expect(a.container.read(appSettingsProvider).launchFilmSeen, isFalse);
    a.router.pop();
    await settle(tester);
    expect(film, findsOneWidget);
  });

  testWidgets('당기면 칸이 나오고 안내가 바뀐다. 칸을 누르면 그 카메라로 바로 찍는다', (tester) async {
    final a = app();
    await a.pump(tester);
    await settle(tester);
    final first = builtInCameras.first;
    await tester.drag(find.byKey(const ValueKey('launch.film')), const Offset(230, 0));
    await settle(tester);
    expect(find.text(en.launchFilmPick), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('launch.frame.${first.id}')));
    await settle(tester);
    expect(film, findsNothing);
    expect(a.router.state.uri.path, Routes.camera);
    expect(a.container.read(cameraControllerProvider).camera, first);
    expect(
      [for (final e in a.analytics.named('launch_film')) e['action']],
      ['shown', 'pulled', 'camera'],
    );
  });

  testWidgets('당기지 못해도 통을 눌러 마지막 칸까지 꺼낸다. 움직임을 줄인 기기에서도', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await app().pump(tester);
    await settle(tester);
    final last = find.byKey(ValueKey('launch.frame.${builtInCameras.last.id}'));
    expect(last, findsNothing);
    for (var i = 0; i < builtInCameras.length; i++) {
      await tester.tap(find.byKey(const ValueKey('launch.canister')));
      await settle(tester);
    }
    expect(last.hitTestable(), findsOneWidget);
  });
}
