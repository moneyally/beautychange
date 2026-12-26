// 내 효과 만들기 (ADR 0066): 조각을 골라 섞고 → 색·크기 → 저장 → 동그라미 → 다시 고치기.
import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:beautychange/features/camera/fx/fx_sprinkle.dart';
import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Finder key(String k) => find.byKey(ValueKey(k));

void main() {
  group('조각', () {
    test('효과마다 재료가 자리로 나뉘고, 하나도 안 버려진다', () {
      for (final e in builtInFaceEffects) {
        final n = FxMix.piecesOf(e.id).values.fold(0, (n, l) => n + l.length);
        final all = (FxMix.recipe(FxMix.of(e))['layers']! as List).length;
        expect(n, greaterThan(0), reason: e.id);
        expect(all, n, reason: '${e.id}: 이어 만들기를 열면 원래 효과 그대로다');
      }
    });

    test('자리마다 고를 것이 있고 같은 조각이 두 번 안 나온다', () {
      for (final s in MixSlot.values) {
        final list = FxMix.choices(s);
        expect(list.length, greaterThan(1), reason: s.name);
        expect({for (final e in list) e.id}.length, list.length);
      }
      expect(
        [for (final e in FxMix.choices(MixSlot.glasses)) e.id],
        isNot(contains('panda_glasses')),
        reason: '반테와 같은 안경이다',
      );
    });

    test('살 위에 놓는 자리엔 검은색이 없다 (얼룩·멍처럼 보인다)', () {
      expect(FxMix.colorsFor(MixSlot.glasses), contains('#17161A'));
      for (final s in [MixSlot.glitter, MixSlot.blush, MixSlot.charm, MixSlot.falling]) {
        expect(FxMix.colorsFor(s), isNot(contains('#17161A')), reason: s.name);
        expect(FxMix.colorsFor(s).length, greaterThan(5));
      }
      expect(FxMix.colorsFor(MixSlot.blush), isNot(contains('#9AA0AA')));
    });

    test('안 바꾼 조각은 원래 값 그대로 · 색을 바꾸면 그 색이 들어간다', () {
      Json only(MixSlot s, MixPiece p) =>
          ((FxMix.recipe(EffectMix({s: p}))['layers']! as List).first as Json).values.first!
              as Json;
      const from = 'geek';
      expect(
        only(MixSlot.glasses, const MixPiece(from)),
        FxMix.piecesOf(from)[MixSlot.glasses]!.first.values.first,
      );
      expect(only(MixSlot.glasses, const MixPiece(from, color: '#FF8FC4'))['body'], '#FF8FC4');
      expect(
        only(MixSlot.blush, const MixPiece('cotton_candy', color: '#C6A2FF'))['col'],
        '#C6A2FF',
      );
      final big = only(MixSlot.charm, const MixPiece('cat_glitter', size: 100));
      final made = only(MixSlot.charm, const MixPiece('cat_glitter'));
      expect(numOf(big['size'], 1), greaterThan(numOf(made['size'], 1) * 1.4));
      expect(
        numOf(big['x'], 0).abs(),
        greaterThan(numOf(made['x'], 0).abs() * 1.2),
        reason: '커진 귀가 이마 가운데서 겹치지 않게 벌어진다',
      );
    });

    test('양은 알갱이를 다시 뿌리지 않는다 (막대를 끌어도 자리가 안 튄다)', () {
      List<Object?> per(int amount) => [
        for (final l
            in FxMix.recipe(
                  EffectMix({MixSlot.glitter: MixPiece('silver_dew', amount: amount)}),
                )['layers']!
                as List)
          ((l as Json)['scatter']! as Json)['per'],
      ];
      expect(per(0), per(100));
    });

    test('색·크기·양을 바꿔도 알갱이를 다시 뿌리지 않는다 (막대를 끌 때 안 멈춘다)', () {
      final j = FxMix.piecesOf('silver_dew')[MixSlot.glitter]!.first['scatter']! as Json;
      final first = Sprinkle(j);
      final n = first.count;
      for (var i = 0; i < 50; i++) {
        final s = Sprinkle({
          ...j,
          'cols': ['FF8FC4'],
          'size': 0.01 + i * 0.0001,
          'dose': 1.5,
        });
        expect(s.count, n);
        expect(s.sharesGrainsWith(first), isTrue);
      }
      expect(Sprinkle({...j, 'seed': 99}).sharesGrainsWith(first), isFalse);
    });

    test('짙은 선글라스를 쓰면 눈을 키우지 않는다', () {
      expect(FxMix.recipe(const EffectMix({MixSlot.glitter: MixPiece('silver_dew')}))['eyes'], 35);
      expect(
        FxMix.recipe(
          const EffectMix({
            MixSlot.glitter: MixPiece('silver_dew'),
            MixSlot.glasses: MixPiece('oval_sun'),
          }),
        )['eyes'],
        isNull,
      );
    });

    test('주사위: 늘 두 자리 넘게, 무료면 무료 조각만, 방금 것과는 다르게', () {
      final catalog = FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects);
      final r = math.Random(7);
      var last = const EffectMix({});
      for (var i = 0; i < 200; i++) {
        final m = FxMix.surprise(r, slots: MixSlot.values, pro: false, not: last);
        expect(m.pieces.length, greaterThanOrEqualTo(2));
        expect(m, isNot(last));
        expect(catalog.ofMix(m)!.tier, ToolTier.free);
        expect(faceFxOf(catalog.ofMix(m)!)!.recipe.isEmpty, isFalse);
        last = m;
      }
    });
  });

  group('화면', () {
    late TestApp app;
    CameraController camera() => app.container.read(cameraControllerProvider.notifier);
    CameraViewState now() => app.container.read(cameraControllerProvider);
    EffectMix? worn() => now().faceEffect?.mix;

    Future<void> open(WidgetTester tester, {String? wearing}) async {
      app = TestApp();
      await app.pump(tester, location: Routes.camera);
      await settle(tester);
      if (wearing != null) {
        unawaited(
          camera().setFaceEffect(app.container.read(faceEffectCatalogProvider).byId(wearing)),
        );
        await settle(tester);
      }
      await tester.tap(find.byTooltip(en.faceEffectTray));
      await settle(tester);
      await tester.tap(key('faceFx.make'));
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, String k) async {
      await tester.ensureVisible(key(k));
      await tester.pumpAndSettle();
      await tester.tap(key(k));
      await settle(tester);
    }

    testWidgets('조각을 고르면 바로 얼굴에 · 저장하면 동그라미로 · 나가면 만들기 전 얼굴', (tester) async {
      await open(tester);
      expect(find.text(en.effectMakeHint), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(of: key('maker.save'), matching: find.byType(FilledButton)),
            )
            .onPressed,
        isNull,
        reason: '고른 것이 없으면 저장할 것도 없다',
      );

      await tap(tester, 'maker.piece.browline');
      expect(worn()!.pieces[MixSlot.glasses], const MixPiece('browline'));
      await tap(tester, 'editor.swatch.#FFFFFF');
      expect(worn()!.pieces[MixSlot.glasses]!.color, '#FFFFFF');
      await tap(tester, 'maker.slot.glitter');
      await tap(tester, 'maker.piece.silver_dew');
      expect(key('maker.slot.glasses.on'), findsOneWidget);
      final made = worn()!;
      expect(made.pieces.length, 2);

      await tap(tester, 'maker.save');
      expect(key('maker'), findsNothing);
      expect(find.text(en.myEffectSavedToast), findsOneWidget);
      expect(now().slot.saved?.name, en.effectMadeName);
      expect(EffectMix.tryParse(now().slot.saved!.faceEffect!), made);
      expect((await app.container.read(myEffectStoreProvider).list()).length, 1);

      unawaited(camera().selectIndex(now().order.originalIndex));
      await settle(tester);
      expect(now().faceEffect, isNull);
    });

    testWidgets('쓰던 효과에서 시작하면 그 조각들이 골라져 있고, 그만두면 쓰던 효과로 돌아온다', (tester) async {
      await open(tester, wearing: 'cat_glitter');
      expect(key('maker.slot.charm.on'), findsOneWidget);
      expect(key('maker.slot.glitter.on'), findsOneWidget);
      await tap(tester, 'maker.slot.charm');
      await tap(tester, 'maker.piece.bunny_glitter');
      expect(worn()!.pieces[MixSlot.charm]!.from, 'bunny_glitter');

      // 만들던 것이 있으면 묻는다.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text(en.effectMakeLeaveTitle), findsOneWidget);
      await tester.tap(find.text(en.editLeaveStay));
      await settle(tester);
      expect(key('maker'), findsOneWidget);
      await tap(tester, 'maker.close');
      await tester.tap(find.text(en.collageLeaveGo));
      await settle(tester);
      expect(key('maker'), findsNothing);
      expect(now().faceEffect?.id, 'cat_glitter');
      expect(await app.container.read(myEffectStoreProvider).list(), isEmpty);
    });

    testWidgets('줄 끝에 있는 조각에서 시작해도 고른 조각이 보인다', (tester) async {
      await open(tester, wearing: 'wing_blue');
      final box = tester.getRect(key('maker.piece.wing_blue'));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(400));
    });

    testWidgets('안 바꿨으면 묻지 않고 닫힌다', (tester) async {
      await open(tester, wearing: 'geek');
      await tap(tester, 'maker.close');
      expect(find.text(en.effectMakeLeaveTitle), findsNothing);
      expect(now().faceEffect?.id, 'geek');
    });

    testWidgets('저장한 것을 다시 고치면 새로 늘지 않고 그 자리에서 바뀐다', (tester) async {
      await open(tester);
      await tap(tester, 'maker.piece.browline');
      await tap(tester, 'maker.save');
      await tester.tap(key('camera.editLook'));
      await settle(tester);
      await tester.tap(key('myEffect.remake'));
      await settle(tester);
      await tap(tester, 'maker.piece.geek');
      await tap(tester, 'maker.save');
      final list = await app.container.read(myEffectStoreProvider).list();
      expect(list.length, 1);
      expect(EffectMix.tryParse(list.single.faceEffect!)!.pieces[MixSlot.glasses]!.from, 'geek');
      expect(worn()!.pieces[MixSlot.glasses]!.from, 'geek');
      expect(list.single.name, en.effectMadeName);
    });

    testWidgets('주사위를 누르면 조각들이 나오고 다시 누르면 바뀐다', (tester) async {
      await open(tester);
      await tap(tester, 'maker.shuffle');
      final first = worn();
      expect(first!.pieces.length, greaterThanOrEqualTo(2));
      await tap(tester, 'maker.shuffle');
      expect(worn(), isNot(first));
    });

    testWidgets('조각 이름은 화면에 안 쓰지만 읽어 준다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(find.bySemanticsLabel(faceEffectLabel(en, 'browline')), findsOneWidget);
      handle.dispose();
    });
  });
}
