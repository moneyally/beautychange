import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/param_icons.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 막대가 지금 무슨 값인지 (화면 읽기 문구 '이름 값' 의 이름).
String sliderName(WidgetTester tester) => tester
    .widget<Slider>(find.byKey(const ValueKey('deck.slider')))
    .semanticFormatterCallback!(0)
    .replaceFirst(RegExp(r' 0$'), '');

/// 조절판: 아이콘 줄 + 큰 막대 하나 (오너 2026-12-21).
void main() {
  test('모든 도구의 조절 값(int·각도)에 아이콘이 있다 (새 값을 넣으면 여기서 알려 준다)', () {
    for (final t in ToolRegistry.builtIn.all) {
      for (final p in t.params) {
        if (p.type != ParamType.int && p.type != ParamType.angle) continue;
        expect(paramIcons.containsKey(p.name), isTrue, reason: '${t.id}.${p.name}');
      }
    }
  });

  Future<(TestApp, EditorArgs)> open(
    WidgetTester tester, {
    required bool full,
    required ToolCategory category,
    required String tool,
  }) async {
    final t = DateTime(2026, 12, 21);
    final app = TestApp(
      fullEngine: full,
      projects: [
        Project(
          id: 'p1',
          sourcePath: '/fake/p1.jpg',
          stack: EditStack.empty,
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: category),
    );
    await tester.tap(find.byKey(ValueKey('editor.tool.$tool')));
    await _settle(tester);
    return (app, EditorArgs(projectId: 'p1', category: category));
  }

  testWidgets('조정은 값마다 아이콘이 있고 막대는 하나다', (tester) async {
    final (app, args) = await open(
      tester,
      full: false,
      category: ToolCategory.adjust,
      tool: 'adjust.basic',
    );
    final c = app.container.read(editorControllerProvider(args).notifier);
    final names = c.paramsOf(ToolRegistry.builtIn['adjust.basic']!).map((p) => p.name).toList();
    expect(names.length, greaterThan(1));
    final row = find.descendant(of: find.byType(SliderDeck), matching: find.byType(Scrollable));
    for (final n in names) {
      await tester.scrollUntilVisible(find.byKey(ValueKey('deck.item.$n')), 60, scrollable: row);
      expect(find.byKey(ValueKey('deck.item.$n')), findsOneWidget, reason: n);
    }
    expect(find.byType(Slider), findsOneWidget);
    expect(sliderName(tester), paramLabel(en, names.first), reason: '처음엔 첫 값');
  });

  testWidgets('아이콘을 누르면 그 값만 막대로 바뀌고, 손댄 값엔 점이 찍힌다', (tester) async {
    final (app, args) = await open(
      tester,
      full: false,
      category: ToolCategory.adjust,
      tool: 'adjust.basic',
    );
    await tester.tap(find.byKey(const ValueKey('deck.item.contrast')));
    await _settle(tester);
    expect(sliderName(tester), paramLabel(en, 'contrast'));
    expect(find.byKey(const ValueKey('deck.item.contrast.changed')), findsNothing);

    // 막대를 오른쪽으로 끌면 값이 올라간다.
    await tester.drag(find.byKey(const ValueKey('deck.slider')), const Offset(80, 0));
    await _settle(tester);
    final d = app.container.read(editorControllerProvider(args)).draft!;
    expect(d.params['contrast'], isA<int>());
    expect(d.params['contrast']! as int, greaterThan(0));
    expect(d.params['brightness'] ?? 0, 0, reason: '다른 값은 그대로');
    expect(find.byKey(const ValueKey('deck.item.contrast.changed')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('deck.value'))).data,
      '${d.params['contrast']}',
    );
  });

  testWidgets('막대를 두 번 누르면 그 값만 원래대로', (tester) async {
    final (app, args) = await open(
      tester,
      full: false,
      category: ToolCategory.adjust,
      tool: 'adjust.basic',
    );
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..setParam('brightness', 20)
      ..setParam('contrast', 30);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('deck.item.contrast')));
    await _settle(tester);
    final slider = find.byKey(const ValueKey('deck.slider'));
    await tester.tap(slider);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(slider);
    await _settle(tester);
    final d = app.container.read(editorControllerProvider(args)).draft!;
    expect(d.params['contrast'], 0);
    expect(d.params['brightness'], 20);
    expect(c.cropping, isFalse);
  });

  testWidgets('값이 하나뿐인 도구(필터 강도)는 아이콘 줄 없이 막대만 (− / + 와 세밀하게는 있음)', (tester) async {
    await open(tester, full: false, category: ToolCategory.filter, tool: 'filter.lut');
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.item.amount')), findsNothing, reason: '아이콘 줄 없음');
    expect(find.byKey(const ValueKey('deck.plus')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.fine')), findsOneWidget);
  });

  testWidgets('− / + 는 1 씩 바꾸고, 끝에서는 눌리지 않는다', (tester) async {
    var v = 99;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => SliderDeck(
              items: [
                DeckItem(
                  id: 'a',
                  label: 'A',
                  icon: Icons.tune,
                  min: 0,
                  max: 100,
                  defaultValue: 0,
                  value: v,
                ),
              ],
              onChanged: (_, x) => set(() => v = x),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('deck.plus')));
    await tester.pump();
    expect(v, 100);
    expect(tester.widget<IconButton>(find.byKey(const ValueKey('deck.plus'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('deck.minus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('deck.minus')));
    await tester.pump();
    expect(v, 98);
  });

  testWidgets('세밀하게: 막대가 지금 값 ±10 만 보여 줘서 끝까지 끌어도 10 만 바뀐다', (tester) async {
    var v = 50;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => SliderDeck(
              items: [
                DeckItem(
                  id: 'a',
                  label: 'A',
                  icon: Icons.tune,
                  min: 0,
                  max: 100,
                  defaultValue: 0,
                  value: v,
                ),
              ],
              onChanged: (_, x) => set(() => v = x),
            ),
          ),
        ),
      ),
    );
    Slider slider() => tester.widget<Slider>(find.byKey(const ValueKey('deck.slider')));
    expect((slider().min, slider().max), (0.0, 100.0));
    await tester.tap(find.byKey(const ValueKey('deck.fine')));
    await tester.pump();
    expect((slider().min, slider().max), (40.0, 60.0));
    expect(slider().divisions, 20, reason: '1 단위로 멈춘다');
    await tester.drag(find.byKey(const ValueKey('deck.slider')), const Offset(2000, 0));
    await _settle(tester);
    expect(v, 60);
  });

  /// 막대 하나 (값은 [read]·[write] 로).
  Widget deck(int Function() read, void Function(int v) write) => MaterialApp(
    theme: buildTheme(Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, set) => SliderDeck(
          items: [
            DeckItem(
              id: 'a',
              label: 'A',
              icon: Icons.tune,
              min: 0,
              max: 100,
              defaultValue: 0,
              value: read(),
            ),
          ],
          onChanged: (_, x) => set(() => write(x)),
        ),
      ),
    ),
  );

  testWidgets('세밀하게를 켠 채 다른 도구로 가면 그 도구의 값에서 다시 잡는다. 두 번 눌러 되돌려도', (tester) async {
    final (app, args) = await open(
      tester,
      full: true,
      category: ToolCategory.beauty,
      tool: 'skin.smooth',
    );
    final c = app.container.read(editorControllerProvider(args).notifier);
    final one = c
        .toolsIn(ToolCategory.beauty)
        .where((t) => c.paramsOf(t).length == 1 && c.paramsOf(t).single.name == 'amount')
        .toList();
    c
      ..openTool(one[0])
      ..setParam('amount', 90);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('deck.fine')));
    await _settle(tester);
    await c.switchTool(one[1]);
    c.setParam('amount', 20);
    await _settle(tester);
    Slider slider() => tester.widget<Slider>(find.byKey(const ValueKey('deck.slider')));
    expect((slider().min, slider().value, slider().max), (10.0, 20.0, 30.0));
    await tester.pumpWidget(const SizedBox());

    var v = 60;
    await tester.pumpWidget(deck(() => v, (x) => v = x));
    await tester.tap(find.byKey(const ValueKey('deck.fine')));
    await tester.pump();
    final at = tester.getCenter(find.byKey(const ValueKey('deck.slider')));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await _settle(tester);
    expect(v, 0);
    expect((slider().min, slider().value, slider().max), (0.0, 0.0, 20.0));
  });

  testWidgets('− / + 를 꾹 누르고 있으면 이어서 바뀌고, 놓거나 손가락이 끊기면 멈춘다', (tester) async {
    var v = 50;
    await tester.pumpWidget(deck(() => v, (x) => v = x));
    final plus = find.byKey(const ValueKey('deck.plus'));
    Future<void> hold(Future<void> Function(TestGesture g) end) async {
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(milliseconds: 600));
      final from = v;
      for (var i = 0; i < 5; i++) {
        await tester.pump(stepRepeat);
      }
      expect(v, greaterThanOrEqualTo(from + 4));
      await end(g);
      await tester.pump();
      final to = v;
      await tester.pump(const Duration(seconds: 1));
      expect(v, to);
    }

    await hold((g) => g.up());
    await hold((g) => g.cancel());
    expect(tester.widget<IconButton>(plus).tooltip, en.deckStepUp, reason: '읽어 주는 이름은 그대로');
  });

  testWidgets('0 이 가운데인 막대는 0 부터 칠한다 (0 이면 안 칠해지고, 왼쪽 값이면 왼쪽으로)', (tester) async {
    Future<(double, double)> painted(int min, int value) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SliderDeck(
              items: [
                DeckItem(
                  id: 'a',
                  label: 'A',
                  icon: Icons.tune,
                  min: min,
                  max: 50,
                  defaultValue: 0,
                  value: value,
                ),
              ],
              onChanged: (_, _) {},
            ),
          ),
        ),
      );
      await _settle(tester);
      final slider = find.byKey(const ValueKey('deck.slider'));
      final accent = SliderTheme.of(tester.element(slider)).activeTrackColor!;
      final rects = <Rect>[];
      final box = tester.renderObject(
        find.descendant(
          of: slider,
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_SliderRenderObjectWidget',
          ),
        ),
      );
      expect(
        box,
        paints..everything((method, args) {
          if (method == #drawRRect && (args[1] as Paint).color.toARGB32() == accent.toARGB32()) {
            rects.add((args[0] as RRect).outerRect);
          }
          return true;
        }),
      );
      final all = (box as RenderBox).size.width;
      final r = rects.single;
      return (r.left / all, r.right / all);
    }

    final (l0, r0) = await painted(-50, 0);
    expect(r0 - l0, lessThan(0.02), reason: '0 이면 안 칠한다');
    final (l1, r1) = await painted(-50, -25);
    expect(r1, closeTo(0.5, 0.03));
    expect(l1, lessThan(0.32));
    final (l2, r2) = await painted(0, 25);
    expect(l2, lessThan(0.1), reason: '0 이 왼쪽 끝이면 보통 막대');
    expect(r2, closeTo(0.5, 0.05));
  });

  testWidgets('고르는 값(종류·켜고 끄기)은 아이콘 줄과 따로 그대로 보인다', (tester) async {
    await open(tester, full: true, category: ToolCategory.filter, tool: 'effect.sparkle');
    expect(find.byType(ParamDeck), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.item.amount')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.item.size')), findsOneWidget);
    expect(find.text(paramValueLabel(en, 'heart')), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
  });
}

/// 여기 사진은 없는 파일이라 끝까지 안 열려 도는 표시가 계속 돈다 → 멈추길 기다리지 않고 움직임이 끝날 만큼만 넘긴다.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}
