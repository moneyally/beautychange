import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 늘 검은 화면(카메라·사진 고르기) 위의 단추가 밝은 화면에서도 단추로 보인다.
/// 2026-12-26 흉내 갤럭시에서 [여러 장]이 흰 바탕에 흰 글씨였다.
void main() {
  double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
    return math.max(x, y) / math.min(x, y);
  }

  void readable(WidgetTester tester, String label, {bool pill = true}) {
    final text = find.text(label);
    final button = find.ancestor(of: text, matching: find.bySubtype<ButtonStyleButton>());
    final fill = tester
        .widget<Material>(find.descendant(of: button, matching: find.byType(Material)).first)
        .color!;
    final ink = tester.widget<RichText>(find.descendant(of: text, matching: find.byType(RichText)));
    expect(contrast(ink.text.style!.color!, fill), greaterThan(4.5), reason: '$label 글자');
    if (pill) {
      expect(contrast(fill, BcColors.light.camera), greaterThan(3), reason: '$label 단추 모양');
    }
  }

  TestApp app({required PermissionState camera}) => TestApp(
    permissions: FakePermissionGateway(
      states: {
        PermissionKind.camera: camera,
        PermissionKind.photosAdd: PermissionState.notRequired,
        PermissionKind.photosFull: PermissionState.granted,
      },
    ),
    gallery: FakePhotoGallery(count: 3),
  );

  testWidgets('사진 고르기: [여러 장]과 [완료]가 읽히고 손잡이는 하나다', (tester) async {
    final a = app(camera: PermissionState.granted);
    await a.pump(tester, location: Routes.home);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.homeStartEditButton).first);
    await tester.pumpAndSettle();
    expect(find.text(en.galleryTitle), findsOneWidget);
    readable(tester, en.galleryMultiButton, pill: false);
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.showDragHandle, isFalse);

    await tester.tap(find.text(en.galleryMultiButton));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Photo from ')).first);
    await tester.pumpAndSettle();
    final done = tester
        .widgetList<Text>(
          find.descendant(of: find.byType(FilledButton), matching: find.byType(Text)),
        )
        .last
        .data!;
    readable(tester, done);
  });

  testWidgets('카메라 권한이 없을 때 [카메라 켜기]가 단추로 보인다', (tester) async {
    final a = app(camera: PermissionState.permanentlyDenied);
    await a.pump(tester, location: Routes.camera);
    await tester.pumpAndSettle();
    // 먼저 뜨는 설정 안내를 닫으면 검은 화면에 단추 하나만 남는다.
    Navigator.of(
      tester.element(find.bySubtype<ButtonStyleButton>().first),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    readable(tester, en.cameraPermissionButton);
  });
}
