import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/open_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 사진 열기: 한 번만 풀어 나눠 쓰고, 안 되면 다시 해 보고, 끝내 안 되면 말해 준다 (빈 화면으로 두지 않는다).
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('open'));
  tearDown(() => dir.deleteSync(recursive: true));

  String write(String name, int r) {
    final path = '${dir.path}/$name';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 30, height: 40)..clear(img.ColorRgb8(r, 100, 100))),
    );
    return path;
  }

  testWidgets('여러 곳이 같은 사진을 달라고 해도 한 번만 풀고, 다 쓰면 놓는다', (tester) async {
    await tester.runAsync(() async {
      final photos = OpenPhotos();
      final path = write('a.png', 200);
      final done = photos.keep(path);
      final got = await Future.wait([photos.take(path), photos.take(path), photos.take(path)]);
      expect(got[0].isCloneOf(got[1]), isTrue);
      expect(got[0].isCloneOf(got[2]), isTrue);
      for (final i in got) {
        i.dispose();
      }
      final again = await photos.take(path);
      expect(again.isCloneOf(got[0]), isTrue, reason: '보여 주는 동안은 풀어 둔 것을 쓴다');
      done();
      done(); // 두 번 놓아도 한 번만.
      final fresh = await photos.take(path);
      expect(fresh.isCloneOf(again), isFalse, reason: '놓은 뒤에는 새로 푼다');
      expect(again.debugGetOpenHandleStackTraces(), hasLength(1), reason: '나눠 준 원본은 놓았다');
      again.dispose();
      fresh.dispose();
    });
  });

  testWidgets('못 연 사진은 기억하지 않는다 — 다시 열면 열린다', (tester) async {
    await tester.runAsync(() async {
      final photos = OpenPhotos();
      final path = '${dir.path}/b.png';
      File(path).writeAsBytesSync([1, 2, 3]);
      final done = photos.keep(path);
      await expectLater(photos.take(path), throwsA(anything));
      write('b.png', 200);
      final image = await photos.take(path);
      expect(image.width, 30);
      image.dispose();
      done();
    });
  });

  testWidgets('그래픽이 잠깐 거절하면 조금 뒤에 다시 하고, 계속 안 되면 알린다', (tester) async {
    await tester.runAsync(() async {
      var n = 0;
      expect(await withRetries(() async => ++n < 3 ? throw Exception('gpu') : n), 3);
      n = 0;
      await expectLater(
        withRetries(() async {
          n++;
          throw Exception('gpu');
        }),
        throwsException,
      );
      expect(n, 3);
    });
  });

  testWidgets('앱이 뒤에 있으면 돌아올 때까지 기다렸다가 다시 한다', (tester) async {
    void state(AppLifecycleState s) => tester.binding.handleAppLifecycleStateChanged(s);
    var n = 0;
    int? got;
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.hidden);
    final wait = withRetries(() async => ++n < 2 ? throw Exception('gpu') : n);
    wait.then((v) => got = v).ignore();
    await tester.pump(const Duration(seconds: 30));
    expect(n, 1, reason: '뒤에 있는 동안은 해 봐야 또 안 된다');
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(got, 2);
  });

  group('편집기 사진', () {
    Widget at(String path) => MaterialApp(
      home: LivePhoto(
        sourcePath: path,
        plan: RenderPlan.build(EditStack.empty),
        luts: LutCache(),
        failed: (_, retry) => TextButton(onPressed: retry, child: const Text('again')),
      ),
    );
    Finder key(String k) => find.byKey(ValueKey(k));

    Future<void> until(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(f, findsOneWidget);
    }

    testWidgets('사진이 늦게 열리면 도는 표시를 보인다', (tester) async {
      await tester.pumpWidget(at(write('c.png', 200)));
      expect(key('live.loading'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: '한순간이면 안 보인다');
      await tester.pump(LivePhoto.slowOpen);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await until(tester, key('editor.live'));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('안 열리면 알리고, 다시 시도하면 연다', (tester) async {
      final path = '${dir.path}/d.png';
      File(path).writeAsBytesSync([1, 2, 3]);
      await tester.pumpWidget(at(path));
      await until(tester, find.text('again'));
      write('d.png', 200);
      await tester.tap(find.text('again'));
      await tester.pump();
      expect(find.text('again'), findsNothing);
      await until(tester, key('editor.live'));
    });

    testWidgets('다른 사진으로 바꾸면 앞 사진을 남겨 두지 않는다', (tester) async {
      await tester.pumpWidget(at(write('e.png', 200)));
      await until(tester, key('editor.live'));
      final bad = '${dir.path}/f.png';
      File(bad).writeAsBytesSync([1, 2, 3]);
      await tester.pumpWidget(at(bad));
      expect(key('editor.live'), findsNothing);
      await until(tester, find.text('again'));
      final next = write('g.png', 60);
      await tester.pumpWidget(at(next));
      await until(tester, key('editor.live'));
      final painter = tester.widget<CustomPaint>(key('editor.live')).painter!;
      // 그리는 붓은 비공개라 든 그림만 꺼내 본다.
      final image = (painter as dynamic).base as ui.Image;
      final px = await tester.runAsync(image.toByteData);
      expect(px!.getUint8(0), 60);
    });
  });
}
