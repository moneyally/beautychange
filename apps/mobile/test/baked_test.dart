import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/baked.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';

/// 보정한 사진은 바뀔 때만 다시 그린다 (발열·그래픽 시간 초과, ADR 0016 보탬).
class _Dots extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFFEEDDCC))
      ..drawCircle(size.center(Offset.zero), size.shortestSide / 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await liveToneProgram();
    await liveWarpProgram();
  });
  setUp(() => dir = Directory.systemTemp.createTempSync('baked'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderBaked baked(WidgetTester tester) => tester.renderObject<RenderBaked>(find.byType(Baked));

  Widget host(Widget child) => MaterialApp(
    home: Center(
      child: RepaintBoundary(
        key: const ValueKey('shot'),
        child: SizedBox(width: 120, height: 160, child: child),
      ),
    ),
  );

  Future<List<int>> pixels(WidgetTester tester) async {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    return (await tester.runAsync(() async {
      final i = await box.toImage();
      final d = (await i.toByteData())!.buffer.asUint8List();
      i.dispose();
      return d;
    }))!;
  }

  testWidgets('굳힌 그림은 바로 그린 것과 같다', (tester) async {
    const paint = CustomPaint(painter: _Dots(Color(0xFFDB0B6E)), child: SizedBox.expand());
    await tester.pumpWidget(host(paint));
    final plain = await pixels(tester);
    await tester.pumpWidget(host(const Baked(pixelWidth: 100, child: paint)));
    final frozen = await pixels(tester);
    expect(frozen, hasLength(plain.length));
    var far = 0;
    for (var i = 0; i < plain.length; i++) {
      if ((plain[i] - frozen[i]).abs() > 40) far++;
    }
    // 동그라미 테두리 한 줄만 조금 다를 수 있다.
    expect(far / plain.length, lessThan(0.01));
  });

  testWidgets('옆이 움직이거나 같은 값으로 다시 만들면 안 굳히고, 값·크기가 바뀌면 다시 굳힌다', (tester) async {
    Widget at(double turn, Color color, {int epoch = 0, double width = 120}) => host(
      Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox(
              width: width,
              child: Baked(
                pixelWidth: 100,
                epoch: epoch,
                child: CustomPaint(painter: _Dots(color), child: const SizedBox.expand()),
              ),
            ),
          ),
          Opacity(
            opacity: turn,
            child: const ColoredBox(color: Color(0x11000000)),
          ),
        ],
      ),
    );
    const pink = Color(0xFFDB0B6E);
    await tester.pumpWidget(at(1, pink));
    expect(baked(tester).bakes, 1);
    for (var i = 1; i <= 10; i++) {
      await tester.pumpWidget(at(1 - i / 20, pink));
    }
    expect(baked(tester).bakes, 1, reason: '옆만 움직였다');
    await tester.pumpWidget(at(0.5, const Color(0xFF2244CC)));
    expect(baked(tester).bakes, 2);
    await tester.pumpWidget(at(0.5, const Color(0xFF2244CC), width: 90));
    expect(baked(tester).bakes, 3);
    await tester.pumpWidget(at(0.5, const Color(0xFF2244CC), width: 90, epoch: 1));
    expect(baked(tester).bakes, 4);
  });

  group('편집기 사진', () {
    final face = testFace();
    final faces = [face]; // 편집기처럼 같은 목록을 계속 준다.

    Future<void> show(WidgetTester tester, {FaceGeometry? ring, int slim = 60}) async {
      final path = '${dir.path}/p.png';
      if (!File(path).existsSync()) {
        File(path).writeAsBytesSync(
          img.encodePng(img.Image(width: 300, height: 400)..clear(img.ColorRgb8(214, 172, 150))),
        );
      }
      final t = DateTime(2026);
      final plan = RenderPlan.build(
        EditStack(
          ops: [
            EditOp(id: 'a', type: 'face.shape.slim', params: {'amount': slim}, createdAt: t),
            EditOp(id: 'b', type: 'skin.smooth', params: const {'amount': 60}, createdAt: t),
            EditOp(
              id: 'c',
              type: 'makeup.look',
              params: const {'look': 'glam', 'amount': 100},
              createdAt: t,
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LivePhoto(sourcePath: path, plan: plan, luts: _luts, faces: faces, ring: ring),
        ),
      );
      for (var i = 0; i < 40 && find.byType(Baked).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      // 읽기(셰이더·그레인·선명한 그림)가 끝날 때까지.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('얼굴 테두리가 사라지는 동안 피부·화장을 다시 그리지 않는다', (tester) async {
      await show(tester);
      final before = baked(tester).bakes;
      await show(tester, ring: face);
      expect(baked(tester).bakes, before, reason: '테두리는 사진 위에 따로 그린다');
      await show(tester, ring: face, slim: 20);
      expect(baked(tester).bakes, greaterThan(before), reason: '값이 바뀌면 다시');
    });

    testWidgets('앱이 뒤에 갔다 오면 만들어 둔 그림을 버리고 다시 만든다', (tester) async {
      await show(tester);
      ui.Image drawn() =>
          (tester.widget<CustomPaint>(find.byKey(const ValueKey('editor.live'))).painter!
                      as dynamic)
                  .mid
              as ui.Image;
      final old = drawn();
      final before = baked(tester).bakes;
      void go(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      // 알림창을 내렸다 올린 정도로는 다시 안 만든다.
      go([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pump();
      expect(baked(tester).bakes, before);
      go([
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pump();
      expect(baked(tester).bakes, greaterThan(before));
      expect(drawn(), isNot(same(old)));
      expect(tester.takeException(), isNull);
    });
  });
}

final LutCache _luts = LutCache();
