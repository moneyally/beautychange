import 'dart:async';
import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/erase_mask.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 가로 [w] × 세로 [h] 회색 PNG (서버로 갈 사진 대신).
Uint8List photoPng(int w, int h) =>
    img.encodePng(img.Image(width: w, height: h)..clear(img.ColorRgb8(120, 130, 140)));

/// 사진 읽기를 정해진 PNG 로 바꿔 끼운다 (실제 파일·사진 줄이기 없이).
Override eraseLoader(Uint8List png) =>
    aiErasePhotoLoaderProvider.overrideWithValue((_) async => png);

/// 보내기 답을 [gate] 가 열릴 때까지 붙잡는 서버.
class _HeldApi extends FakeAiApi {
  final gate = Completer<void>();
  bool asked = false;

  @override
  Future<AiJob> create(AiJobRequest req) async {
    asked = true;
    await gate.future;
    return await super.create(req);
  }
}

void main() {
  group('마스크 그림', () {
    testWidgets('칠한 곳은 완전 투명, 나머지는 불투명, 크기는 사진과 같다', (tester) async {
      final png = await tester.runAsync(
        () => renderEraseMask(
          const [
            EraseStroke([Offset(0.1, 0.5), Offset(0.5, 0.5)], 0.2),
            EraseStroke([Offset(0.9, 0.1)], 0.1),
          ],
          80,
          40,
        ),
      );
      expect(pngSize(png!), (80, 40));
      expect(png[25], 6, reason: 'RGBA — 서버 mask_ok 의 투명도 검사');
      final m = img.decodePng(png)!;
      expect(m.getPixel(20, 20).a, 0, reason: '칠한 선 위');
      expect(m.getPixel(72, 4).a, 0, reason: '한 번 톡 찍은 점');
      expect(m.getPixel(70, 35).a, 255, reason: '안 칠한 곳');
      expect(m.getPixel(2, 2).a, 255);
    });

    testWidgets('지우개는 그 앞에 칠한 것만 걷어 내고, 다 걷어 내면 보낼 마스크가 없다(null)', (tester) async {
      const line = [Offset(0.1, 0.5), Offset(0.9, 0.5)];
      final (some, none) = (await tester.runAsync(
        () async => (
          await renderEraseMask(
            const [
              EraseStroke(line, 0.2),
              EraseStroke([Offset(0.5, 0.5)], 0.5, erase: true),
              EraseStroke([Offset(0.5, 0.5)], 0.1),
            ],
            80,
            40,
          ),
          await renderEraseMask(
            const [EraseStroke(line, 0.2), EraseStroke(line, 0.4, erase: true)],
            80,
            40,
          ),
        ),
      ))!;
      final m = img.decodePng(some!)!;
      expect(m.getPixel(12, 20).a, 0, reason: '안 걷은 끝');
      expect(m.getPixel(46, 20).a, 255, reason: '지우개가 지나간 곳');
      expect(m.getPixel(40, 20).a, 0, reason: '지우개 뒤에 다시 칠한 곳');
      expect(none, isNull);
    });

    test('PNG 머리에서 크기를 읽고, PNG 가 아니면 null', () {
      expect(pngSize(photoPng(33, 17)), (33, 17));
      expect(pngSize(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('서버 마스크 오류는 다시 칠하라는 문구로', () {
      for (final c in ['mask_required', 'bad_mask', 'mask_not_allowed']) {
        expect(aiProblemOf(AiApiException(c, 400)), AiProblem.mask);
      }
    });
  });

  group('지우기 화면', () {
    testWidgets('칠하기 전엔 흐리고, 칠한 뒤 누르면 사진과 같은 크기 마스크를 함께 보낸다', (tester) async {
      final api = FakeAiApi();
      final photo = photoPng(60, 40);
      final app = TestApp(
        aiApi: api,
        extraPrefs: {'ai.consent.v1': true},
        extraOverrides: [eraseLoader(photo)],
      );
      await app.pump(tester, location: Routes.aiEraseWith('/fake/p.jpg'));
      FilledButton send() =>
          tester.widget<FilledButton>(find.byKey(const ValueKey('ai.erase.send')));
      expect(send().onPressed, isNull, reason: '칠하기 전엔 흐림');
      await tester.drag(find.byKey(const ValueKey('ai.erase.canvas')), const Offset(80, 10));
      await tester.pumpAndSettle();
      expect(send().onPressed, isNotNull);
      // 되돌리면 칠한 게 없어 다시 흐림.
      await tester.tap(find.byKey(const ValueKey('ai.erase.undo')));
      await tester.pumpAndSettle();
      expect(send().onPressed, isNull);
      await tester.drag(find.byKey(const ValueKey('ai.erase.canvas')), const Offset(80, 10));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('ai.erase.send')));
        for (var i = 0; i < 50 && app.router.state.matchedLocation != Routes.ai; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      // 만드는 중 화면은 계속 움직여서 끝까지 기다리지 않고 몇 장만 그린다.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.created, hasLength(1));
      final req = api.created.single;
      expect(req.template, 'erase');
      expect(req.images.single, photo, reason: '화면에 띄운 사진 그대로 보낸다');
      expect(req.prompt, isNull);
      expect(pngSize(req.mask!), (60, 40));
      final m = img.decodePng(req.mask!)!;
      expect(m.data!.any((p) => p.a == 0), isTrue, reason: '칠한 곳이 있다');
      expect(m.data!.any((p) => p.a == 255), isTrue, reason: '안 칠한 곳도 있다');
      // 따로 작업 화면으로 가지 않고 AI 대화창 안에서 이어서 만든다 (오너 2026-12-27).
      expect(app.router.state.matchedLocation, Routes.ai);
      final turn = app.container.read(aiThreadProvider).single;
      expect((turn.status, turn.jobId != null), (AiTurnStatus.making, true));
      expect(find.byKey(ValueKey('ai.run.${turn.id}')), findsOneWidget, reason: '진행 줄');
    });

    group('붓', () {
      final canvas = find.byKey(const ValueKey('ai.erase.canvas'));
      Finder key(String k) => find.byKey(ValueKey('ai.erase.$k'));
      List<EraseStroke> strokes(WidgetTester tester) =>
          tester.widget<EraseCanvas>(find.byType(EraseCanvas)).strokes;
      bool on(WidgetTester tester, String k) => switch (tester.widget(key(k))) {
        final IconButton b => b.onPressed != null,
        final FilledButton b => b.onPressed != null,
        _ => false,
      };
      Future<FakeAiApi> open(WidgetTester tester) async {
        final api = FakeAiApi();
        final app = TestApp(
          aiApi: api,
          extraPrefs: {'ai.consent.v1': true},
          extraOverrides: [eraseLoader(photoPng(60, 60))],
        );
        await app.pump(tester, location: Routes.aiEraseWith('/fake/p.jpg'));
        return api;
      }

      testWidgets('되돌리기·다시 하기·모두 지우기, 새로 칠하면 다시 하기는 비운다', (tester) async {
        await open(tester);
        await tester.drag(canvas, const Offset(60, 0));
        await tester.drag(canvas, const Offset(0, 60));
        await tester.pumpAndSettle();
        final two = strokes(tester);
        expect(two, hasLength(2));
        await tester.tap(key('clear'));
        await tester.pumpAndSettle();
        expect(strokes(tester), isEmpty);
        await tester.tap(key('redo'));
        await tester.tap(key('redo'));
        await tester.pumpAndSettle();
        expect(strokes(tester), two, reason: '같은 순서로 돌아온다');
        await tester.tap(key('undo'));
        await tester.pumpAndSettle();
        expect(on(tester, 'redo'), isTrue);
        await tester.drag(canvas, const Offset(30, 30));
        await tester.pumpAndSettle();
        expect(on(tester, 'redo'), isFalse);
      });

      testWidgets('두 손가락으로 벌리면 확대되고 획은 안 남는다. 확대하면 같은 붓이 더 작은 자리를 칠한다', (tester) async {
        await open(tester);
        await tester.tapAt(tester.getCenter(canvas));
        await tester.pumpAndSettle();
        final before = strokes(tester).single.width;
        final wide = tester.getRect(canvas).width;
        final c = tester.getCenter(canvas);
        final a = await tester.startGesture(c - const Offset(30, 0));
        final b = await tester.startGesture(c + const Offset(30, 0), pointer: 9);
        await a.moveBy(const Offset(-30, 0));
        await b.moveBy(const Offset(30, 0));
        await tester.pump();
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
        expect(strokes(tester), hasLength(1), reason: '벌리는 손가락은 칠이 아니다');
        expect(tester.getRect(canvas).width, closeTo(wide * 2, 1));
        await tester.tapAt(c);
        await tester.pumpAndSettle();
        expect(strokes(tester).last.width, closeTo(before / 2, 1e-6));
        // 확대해도 손가락 밑에 칠해진다 (가운데를 벌렸으니 가운데 그대로).
        expect(strokes(tester).last.points.single.dx, closeTo(0.5, 0.01));
      });

      testWidgets('지우개만 있으면 보낼 수 없고, 다 걷어 낸 채 보내면 크레딧 없이 알려 준다', (tester) async {
        final api = await open(tester);
        await tester.tap(key('rubber'));
        await tester.pumpAndSettle();
        await tester.drag(canvas, const Offset(60, 0));
        await tester.pumpAndSettle();
        expect(strokes(tester).single.erase, isTrue);
        expect(on(tester, 'send'), isFalse);
        await tester.tap(key('clear'));
        await tester.tap(key('paint'));
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getCenter(canvas));
        await tester.tap(key('rubber'));
        await tester.pumpAndSettle();
        await tester.drag(canvas, const Offset(40, 0));
        await tester.pumpAndSettle();
        expect(on(tester, 'send'), isTrue);
        await tester.runAsync(() async {
          await tester.tap(key('send'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();
        expect(find.text(en.aiEraseNothing), findsOneWidget);
        expect(api.created, isEmpty);
        expect(on(tester, 'send'), isTrue, reason: '다시 칠할 수 있다');
      });
    });

    testWidgets('보내는 동안에도 묻고 나갈 수 있고, 만든 것은 보관함에 남는다', (tester) async {
      final api = _HeldApi();
      final app = TestApp(
        aiApi: api,
        extraPrefs: {'ai.consent.v1': true},
        extraOverrides: [eraseLoader(photoPng(60, 40))],
      );
      await app.pump(tester, location: Routes.aiEraseWith('/fake/p.jpg'));
      await tester.drag(find.byKey(const ValueKey('ai.erase.canvas')), const Offset(80, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai.erase.send')));
      for (var i = 0; i < 60 && !api.asked; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(api.asked, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(en.collageLeaveGo));
      await tester.pumpAndSettle();
      final left = app.router.state.matchedLocation;
      expect(left, isNot(Routes.aiErase));
      api.gate.complete();
      await tester.pumpAndSettle();
      expect(app.container.read(aiHistoryProvider).single.jobId, 'job-1');
      expect(app.router.state.matchedLocation, left, reason: '나간 사람을 끌고 가지 않는다');
      expect(app.container.read(aiThreadProvider), isEmpty, reason: '대화에도 끼워 넣지 않는다');
    });

    testWidgets('사진을 못 읽으면 그 이유를 보여 주고 보내기를 막는다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraOverrides: [
          aiErasePhotoLoaderProvider.overrideWithValue((_) async => throw StateError('깨짐')),
        ],
      );
      await app.pump(tester, location: Routes.aiEraseWith('/fake/broken.jpg'));
      expect(find.byKey(const ValueKey('ai.erase.failed')), findsOneWidget);
      final send = tester.widget<FilledButton>(find.byKey(const ValueKey('ai.erase.send')));
      expect(send.onPressed, isNull);
    });
  });

  group('AI 탭 ＋ 메뉴', () {
    testWidgets('＋ 를 누르면 [사진 넣기]·[칠해서 지우기], 지우기를 고르면 사진을 골라 붓 화면으로', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: {galleryPromptedKey: true},
        extraOverrides: [eraseLoader(photoPng(30, 30))],
      )..systemPickResult = '/fake/picked.jpg';
      await app.pump(tester, location: Routes.ai);
      expect(find.byKey(const ValueKey('ai.tab.erase')), findsNothing, reason: '빈 화면엔 없다');
      await tester.tap(find.byKey(const ValueKey('ai.tab.photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai.plus.photo')), findsOneWidget);
      expect(find.text(en.aiTplErase), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai.plus.erase')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.aiErase);
      expect(app.router.state.uri.queryParameters.values, contains('/fake/picked.jpg'));
    });

    testWidgets('＋ 에서 [사진 넣기]를 고르면 입력창에 사진이 붙는다 (메뉴는 닫힌다)', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), extraPrefs: {galleryPromptedKey: true})
        ..systemPicksResult = ['/fake/a.jpg'];
      await app.pump(tester, location: Routes.ai);
      await tester.tap(find.byKey(const ValueKey('ai.tab.photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai.plus.photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai.plus.photo')), findsNothing);
      expect(find.byKey(const ValueKey('ai.tab.photoChip.0')), findsOneWidget);
    });
  });
}
