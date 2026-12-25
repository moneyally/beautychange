// 내 효과 (ADR 0059): 지금 화면을 저장 → 카메라를 옆으로 밀면 동그라미로 → 이름 바꾸기·지우기·되돌리기.
import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_thumb.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:drift/native.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

final Finder strip = find.byKey(const ValueKey('camera.filterStrip'));
final Finder saveButton = find.byKey(const ValueKey('camera.saveLook'));
final Finder editButton = find.byKey(const ValueKey('camera.editLook'));

void main() {
  late TestApp app;

  Future<void> open(WidgetTester tester) async {
    app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
  }

  CameraController camera() => app.container.read(cameraControllerProvider.notifier);
  CameraViewState now() => app.container.read(cameraControllerProvider);
  FaceEffectDef face(int i) => app.container.read(faceEffectCatalogProvider).effects[i];
  String name(WidgetTester t) =>
      t.widget<Text>(find.byKey(const ValueKey('camera.filterName'))).data!;

  /// 얼굴 효과를 켜고 저장한다.
  Future<void> wearAndSave(WidgetTester tester, int i) async {
    unawaited(camera().setFaceEffect(face(i)));
    await settle(tester);
    await tester.tap(saveButton);
    await settle(tester);
  }

  testWidgets('셔터 고리와 옆 동그라미가 붙지 않는다', (tester) async {
    await open(tester);
    final ring = tester.getRect(find.byKey(const ValueKey('camera.shutter')));
    final next = tester.getCenter(strip).dx + FilterCarousel.item - 26; // 동그라미 지름 52
    expect(next - ring.right, greaterThanOrEqualTo(10));
  });

  testWidgets('원본엔 저장 버튼이 없고, 얼굴 효과를 켜면 생긴다', (tester) async {
    await open(tester);
    expect(saveButton, findsNothing);
    unawaited(camera().setFaceEffect(face(0)));
    await settle(tester);
    expect(saveButton, findsOneWidget);
    expect(name(tester), faceEffectLabel(en, face(0).id), reason: '쓰고 있는 것의 이름');
    await tester.tap(find.byTooltip(en.cameraFilterOriginal));
    await settle(tester);
    expect(now().faceEffect, isNull, reason: '이름 칸 X 로 바로 벗는다');
    expect(name(tester), en.filterOriginal);
  });

  testWidgets('한 번 누르면 저장되고, 이름이 알아서 붙고, 그 동그라미가 가운데에 온다', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    expect(find.text(en.myEffectSavedToast), findsOneWidget);
    expect(now().slot.saved?.faceEffect, face(0).id);
    expect(name(tester), faceEffectLabel(en, face(0).id));
    expect(find.descendant(of: strip, matching: find.byType(FaceFxThumb)), findsOneWidget);
    expect(saveButton, findsNothing, reason: '이미 저장한 화면');
    expect((await app.container.read(myEffectStoreProvider).list()).length, 1);
    // 안내가 셔터를 덮으면 저장하자마자 못 찍는다.
    final toast = tester.getRect(
      find
          .descendant(
            of: find.byKey(const ValueKey('camera.toast')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(toast.bottom, lessThan(tester.getRect(strip).top));
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text(en.myEffectSavedToast), findsNothing, reason: '버튼이 있어도 알아서 사라진다');
  });

  testWidgets('원본에서 오른쪽으로 밀면 저장한 효과, 더 밀면 그 전 것. 왼쪽으로 밀면 카메라·필터', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    await tester.tap(find.byTooltip(en.cameraFilterOriginal));
    await settle(tester);
    unawaited(camera().setFaceEffect(null));
    await settle(tester);
    await wearAndSave(tester, 1);
    await tester.tap(find.byTooltip(en.cameraFilterOriginal));
    await settle(tester);
    expect(now().slot.isOriginal, isTrue);

    await tester.drag(strip, const Offset(FilterCarousel.item, 0));
    await settle(tester);
    expect(now().slot.saved?.faceEffect, face(1).id, reason: '방금 만든 것이 먼저');
    expect(now().faceEffect?.id, face(1).id, reason: '밀면 바로 쓴다');
    await tester.drag(strip, const Offset(FilterCarousel.item, 0));
    await settle(tester);
    expect(now().slot.saved?.faceEffect, face(0).id);
    await tester.drag(strip, const Offset(-FilterCarousel.item * 3, 0));
    await settle(tester);
    expect(now().camera, isNotNull, reason: '원본 오른쪽은 예전 그대로');
  });

  testWidgets('구경만 하고 나오면 쓰던 얼굴 효과로 돌아온다', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    unawaited(camera().selectIndex(now().order.originalIndex));
    await settle(tester);
    unawaited(camera().setFaceEffect(face(2)));
    await settle(tester);
    unawaited(camera().selectIndex(now().order.originalIndex - 1));
    await settle(tester);
    expect(now().faceEffect?.id, face(0).id);
    unawaited(camera().selectIndex(now().order.originalIndex));
    await settle(tester);
    expect(now().faceEffect?.id, face(2).id);
  });

  testWidgets('같은 것을 또 저장하면 하나 더 생기지 않고, 다른 것은 이름에 번호가 붙는다', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    unawaited(camera().selectIndex(now().order.originalIndex));
    await settle(tester);
    await wearAndSave(tester, 0);
    Future<List<SavedLook>> all() => app.container.read(myEffectStoreProvider).list();
    expect((await all()).length, 1);

    // 같은 얼굴 효과 + 카메라 묶음 → 다른 효과라 하나 더.
    unawaited(camera().selectIndex(now().order.originalIndex + 1));
    await settle(tester);
    await wearAndSave(tester, 0);
    final list = await all();
    expect(list.length, 2);
    expect(list.first.look, startsWith('camera:'));
    expect(list.first.name, '${faceEffectLabel(en, face(0).id)} 2');
  });

  testWidgets('내 효과의 막대는 그 효과만 바꾸고 다시 켜도 남는다', (tester) async {
    await open(tester);
    unawaited(camera().selectIndex(now().order.originalIndex + 1));
    await settle(tester);
    final before = now().intensity;
    await tester.tap(saveButton);
    await settle(tester);
    unawaited(camera().setIntensity(12));
    await settle(tester);
    camera().commitIntensity();
    await settle(tester);
    expect(now().intensity, 12);
    expect((await app.container.read(myEffectStoreProvider).list()).single.amount, 12);
    unawaited(camera().selectIndex(now().order.originalIndex + 1));
    await settle(tester);
    expect(now().intensity, before, reason: '원래 카메라 묶음은 그대로');
  });

  testWidgets('이름 바꾸기', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    await tester.tap(editButton);
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('myEffect.name')), '  졸업식  ');
    await tester.tap(find.byKey(const ValueKey('myEffect.done')));
    await settle(tester);
    expect(name(tester), '졸업식');
  });

  testWidgets('옆에 있는 동그라미를 길게 눌러 지우고, 되돌리면 그대로 돌아온다', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    await tester.tap(find.byTooltip(en.cameraFilterOriginal));
    await settle(tester);
    await tester.longPress(find.descendant(of: strip, matching: find.byType(FaceFxThumb)));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('myEffect.delete')));
    await settle(tester);
    expect(now().order.originalIndex, 0);
    expect(find.text(en.myEffectDeletedToast), findsOneWidget);
    await tester.tap(find.text(en.editorUndo));
    await settle(tester);
    expect(now().order.originalIndex, 1);
    expect(now().slot.isOriginal, isTrue, reason: '보고 있던 칸은 그대로');
  });

  testWidgets('쓰고 있던 것을 지우면 원본으로 나오고 쓰던 얼굴 효과도 돌아온다', (tester) async {
    await open(tester);
    await wearAndSave(tester, 0);
    final id = now().slot.saved!.id;
    unawaited(camera().deleteLook(id));
    await settle(tester);
    expect(now().slot.isOriginal, isTrue);
    expect(now().faceEffect?.id, face(0).id, reason: '저장하기 전에 켜 두었던 것');
  });

  testWidgets('고르는 판: 내 효과가 있을 때만 맨 앞에 탭이 생긴다', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await settle(tester);
    expect(find.text(en.myEffectTitle), findsNothing);
    await tester.tap(find.byTooltip(en.commonClose).last);
    await settle(tester);
    await wearAndSave(tester, 0);
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await settle(tester);
    expect(find.text(en.myEffectTitle), findsOneWidget);
    expect(find.byKey(ValueKey('camera.pick.${now().slot.id}')), findsOneWidget);
  });

  test('저장 형식: 되읽으면 같고, 모르는 판은 목록에서만 빠진다', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = MyEffectStore(db);
    const a = SavedLook(id: 'a', name: '가', look: 'camera:x', amount: 30, grain: 70);
    await store.add(a, at: DateTime(2026, 12, 26));
    await db
        .into(db.myEffects)
        .insert(MyEffectsCompanion.insert(id: 'b', name: '나', effectJson: '{"v":9}', createdAt: 1));
    expect(await store.list(), [a]);
    expect((await db.select(db.myEffects).get()).length, 2);
  });
}
