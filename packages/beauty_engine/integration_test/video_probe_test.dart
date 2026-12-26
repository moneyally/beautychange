// 동영상 굽기가 진짜 기기 그래픽에서 계산대로 되나 (tool/device/video_probe/make.sh 가 만든 작은 앱에서 돈다, ADR 0048).
// 구운 영상은 바깥으로 꺼내 tool/device/video_probe/check.py 가 픽셀로 견준다.
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Float64List;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

// 결과는 기기 로그로만 나간다 (시험 전용 파일).
// ignore: avoid_print
void say(String s) => print(s);

/// [w]×[h] 를 색 함수로 채운다.
Pixels paint(int w, int h, (int, int, int) Function(int x, int y) color) {
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = color(x, y);
      px.setAll((y * w + x) * 4, [r, g, b, 255]);
    }
  }
  return Pixels(w, h, px);
}

/// 검은 바탕(왼쪽)·흰 바탕(오른쪽) 한 벌. null = 바탕 그대로.
Pixels pair(int w, int h, (int, int, int)? Function(int x, int y) color) =>
    paint(w * 2, h, (x, y) => color(x % w, y) ?? (x < w ? (0, 0, 0) : (255, 255, 255)));

VideoLook lookOf({Pixels? lut, int lutSize = 0, Pixels? tone, Pixels? stamp}) => VideoLook(
  lut: lut ?? Pixels.solid(0, 0, 0),
  lutSize: lutSize,
  intensity: lut == null ? 0 : 1,
  dodge: Pixels.solid(0, 0, 0),
  tone: tone ?? Pixels.plainPair(),
  stamp: stamp ?? Pixels.plainPair(),
  grainGray: Pixels.solid(128, 128, 128),
  grainColor: Pixels.solid(128, 128, 128),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('굽기', (tester) async {
    final dir = await getTemporaryDirectory();
    final data = await rootBundle.load('assets/clip.mp4');
    final clip = File('${dir.path}/clip.mp4')
      ..writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final renderer = PigeonVideoRenderer();

    Future<void> hand(String name, String path) async {
      say('PROBE_FILE:$name=$path');
      final end = DateTime.now().add(const Duration(seconds: 30));
      while (!File('$path.copied').existsSync() && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    // 1) 아무것도 안 입히고: 색·방향·소리가 그대로여야 한다.
    final seen = <double>[];
    var watch = Stopwatch()..start();
    final plain = await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/plain.mp4',
        width: 360,
        height: 640,
        look: lookOf(),
      ),
      onProgress: seen.add,
    );
    say(
      'PROBE: 그대로 ${watch.elapsedMilliseconds}ms · 길이 ${plain.duration.inMilliseconds}ms · 진행 ${seen.length}번',
    );
    expect(plain.duration.inMilliseconds, closeTo(2000, 300));
    await hand('plain', plain.path);

    // 2) 빨강·파랑을 바꾸는 색표 + 밝기 0.8 + 거울 + 3:4 자르기 + 종이 + 도장 + 움직이는 네모, 소리 없이.
    const n = 9;
    final times = <int>[];
    watch = Stopwatch()..start();
    final look = await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/look.mp4',
        width: 400,
        height: 560,
        crop: const Rect.fromLTWH(0, 0.125, 1, 0.75),
        inner: const Rect.fromLTWH(20 / 400, 20 / 560, 360 / 400, 480 / 560),
        mirror: true,
        sound: false,
        look: lookOf(
          lutSize: n,
          lut: paint(n * n, n, (x, y) {
            int v(int i) => (i * 255 / (n - 1)).round();
            return (v(x ~/ n), v(y), v(x % n)); // r 자리에 b, b 자리에 r
          }),
          tone: paint(4, 2, (x, _) => x < 2 ? (0, 0, 0) : (204, 204, 204)),
          stamp: pair(400, 560, (x, y) {
            if (x >= 300 && x < 360 && y >= 440 && y < 480) return (0, 255, 0);
            final photo = x >= 20 && x < 380 && y >= 20 && y < 500;
            return photo ? null : (255, 255, 255);
          }),
        ),
        overlay: (at) async {
          times.add(at.inMilliseconds);
          final left = at.inMilliseconds / 1000 * 0.5;
          return pair(180, 240, (x, y) {
            final (u, v) = (x / 180, y / 240);
            return u >= left && u < left + 0.1 && v >= 0.1 && v < 0.2 ? (255, 255, 255) : null;
          });
        },
      ),
    );
    say(
      'PROBE: 느낌 ${watch.elapsedMilliseconds}ms · 겹침 ${times.length}장 ${times.take(4).toList()}…${times.last}',
    );
    expect(times.length, greaterThan(56), reason: '2초에 30장씩, 빠진 장 없이');
    expect(times.last, greaterThan(1800));
    await hand('look', look.path);

    // 2-2) 가운데 1초만, 1초에 10장까지. 겹침 시각은 0 부터.
    final cutTimes = <int>[];
    final cut = await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/cut.mp4',
        width: 360,
        height: 640,
        start: const Duration(milliseconds: 500),
        end: const Duration(milliseconds: 1500),
        maxFps: 10,
        look: lookOf(),
        overlay: (at) async {
          cutTimes.add(at.inMilliseconds);
          return Pixels.plainPair();
        },
      ),
    );
    say('PROBE: 자르기 ${cut.duration.inMilliseconds}ms · 겹침 $cutTimes');
    expect(cut.duration.inMilliseconds, closeTo(1000, 150));
    expect(cutTimes.first, lessThan(120));
    expect(cutTimes.last, lessThan(1100));
    await hand('cut', cut.path);

    // 2-3) 두 배 빠르게 (소리도). 0.5~1.5초가 0.5초가 되고, 겹침 시각은 빨라진 뒤의 시각.
    final fastTimes = <int>[];
    final fast = await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/fast.mp4',
        width: 360,
        height: 640,
        start: const Duration(milliseconds: 500),
        end: const Duration(milliseconds: 1500),
        maxFps: 30,
        speed: 2,
        look: lookOf(),
        overlay: (at) async {
          fastTimes.add(at.inMilliseconds);
          return Pixels.plainPair();
        },
      ),
    );
    say('PROBE: 두 배 ${fast.duration.inMilliseconds}ms · 겹침 $fastTimes');
    expect(fast.duration.inMilliseconds, closeTo(500, 120));
    expect(fastTimes.last, lessThan(620));
    await hand('fast', fast.path);

    // 2-3-1) 눈 크기 (ADR 0064): 1초부터만 두 자리를 키우고 줄인다.
    final eyes = Float64List(61 * 24);
    for (var cell = 30; cell < 61; cell++) {
      eyes.setAll(cell * 24, const [0.5, 0.4, 0.3, 0.6, 0.25, 0.8, 0.2, -0.5]);
    }
    final eyed = await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/eyes.mp4',
        width: 360,
        height: 640,
        look: lookOf(),
        eyes: eyes,
      ),
    );
    await hand('eyes', eyed.path);

    // 2-4) 장면 다섯 장을 갔다가 되돌아오게 (왔다갔다 찍기, ADR 0063). 장면 k = 회색 바탕에 빨간 네모가 32k 자리.
    const cw = 208;
    const ch = 352;
    final frames = BytesBuilder(copy: false);
    for (var k = 0; k < 5; k++) {
      final f = Uint8List(cw * ch * 3 ~/ 2)
        ..fillRange(0, cw * ch, 60 + k * 30)
        ..fillRange(cw * ch, cw * ch * 3 ~/ 2, 128);
      for (var y = 96; y < 160; y++) {
        for (var x = k * 32; x < k * 32 + 48; x++) {
          f[y * cw + x] = 63; // 빨강 (BT.709 좁은 범위)
          if (y.isEven && x.isEven) {
            final c = cw * ch + (y ~/ 2) * cw + x;
            f[c] = 102;
            f[c + 1] = 240;
          }
        }
      }
      frames.add(f);
    }
    final raw = File('${dir.path}/frames.nv12')..writeAsBytesSync(frames.takeBytes());
    ClipJob loop(List<int> order) => ClipJob(
      framesPath: raw.path,
      outPath: '${dir.path}/loop.mp4',
      width: cw,
      height: ch,
      order: order,
      fps: 10,
      bitrate: 4000000,
    );
    watch = Stopwatch()..start();
    final looped = await renderer.clip(loop(const [0, 1, 2, 3, 4, 3, 2, 1]));
    say('PROBE: 왔다갔다 ${watch.elapsedMilliseconds}ms · 길이 ${looped.duration.inMilliseconds}ms');
    expect(looped.duration.inMilliseconds, 800);
    await hand('loop', looped.path);
    await expectLater(
      renderer.clip(loop(const [0, 9])),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.decode)),
    );

    // 2-5) 장면 꺼내기 (앨범 영상에서 얼굴 찾기, ADR 0065): 0.4초부터 1초에 다섯 장, 긴 변 320.
    final scanner = PigeonVideoScanner();
    final scenes = <VideoScene>[];
    Future<int> scan({int most = 99}) => scanner.scan(
      clip.path,
      start: const Duration(milliseconds: 400),
      end: const Duration(milliseconds: 1600),
      fps: 5,
      longEdge: 320,
      onScene: (x) async {
        scenes.add(x);
        return scenes.length < most;
      },
    );
    watch = Stopwatch()..start();
    expect(await scan(), scenes.length);
    final at = [for (final x in scenes) x.at.inMilliseconds];
    say(
      'PROBE: 장면 ${watch.elapsedMilliseconds}ms · $at · ${scenes.first.width}×${scenes.first.height}',
    );
    expect(at, hasLength(6));
    for (final (i, t) in at.indexed) {
      expect(t, closeTo(400 + 200 * i, 40));
    }
    final mid = scenes[3];
    expect((mid.width, mid.height, mid.rotation), (180, 320, 0));
    // 색을 견주게 바로 세운 PPM 으로 꺼낸다.
    final ppm = BytesBuilder()..add('P6\n${mid.width} ${mid.height}\n255\n'.codeUnits);
    for (var y = 0; y < mid.height; y++) {
      for (var x = 0; x < mid.width; x++) {
        final i = y * mid.bytesPerRow;
        if (mid.bgra) {
          final p = i + x * 4;
          ppm.add([mid.bytes[p + 2], mid.bytes[p + 1], mid.bytes[p]]);
        } else {
          // 좁은 범위 BT.709 (영상이 담고 있는 그대로).
          final c = mid.width * mid.height + (y ~/ 2) * mid.width + (x & ~1);
          final l = (mid.bytes[i + x] - 16) * 255 / 219;
          final v = (mid.bytes[c] - 128) * 255 / 224;
          final u = (mid.bytes[c + 1] - 128) * 255 / 224;
          int byte(double n) => n.round().clamp(0, 255);
          ppm.add([byte(l + 1.5748 * v), byte(l - 0.1873 * u - 0.4681 * v), byte(l + 1.8556 * u)]);
        }
      }
    }
    await hand('scene', (File('${dir.path}/scene.ppm')..writeAsBytesSync(ppm.takeBytes())).path);
    scenes.clear();
    expect(await scan(most: 2), 2, reason: '그만하라면 거기서 멈춘다');
    await expectLater(
      scanner.scan(
        '${dir.path}/none.mp4',
        start: Duration.zero,
        end: const Duration(seconds: 1),
        fps: 5,
        longEdge: 320,
        onScene: (_) async => true,
      ),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.decode)),
    );

    // 3) 도는 중엔 새 일을 거절하고, 멈추면 cancelled 로 끝나고, 그 뒤 다시 구울 수 있다.
    VideoRenderJob again(String name) => VideoRenderJob(
      sourcePath: clip.path,
      outPath: '${dir.path}/$name.mp4',
      width: 360,
      height: 640,
      look: lookOf(),
      overlay: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return Pixels.plainPair();
      },
    );
    Matcher code(EngineErrorCode c) =>
        throwsA(isA<EngineException>().having((e) => e.code, 'code', c));
    final slow = expectLater(renderer.render(again('cancelled')), code(EngineErrorCode.cancelled));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await expectLater(renderer.render(again('second')), code(EngineErrorCode.busy));
    await renderer.cancel();
    await slow;
    expect(File('${dir.path}/cancelled.mp4').existsSync(), isFalse, reason: '굽다 만 파일은 지운다');
    await renderer.render(
      VideoRenderJob(
        sourcePath: clip.path,
        outPath: '${dir.path}/after.mp4',
        width: 360,
        height: 640,
        look: lookOf(),
      ),
    );

    // 4) 못 여는 파일은 decode.
    await expectLater(
      renderer.render(
        VideoRenderJob(
          sourcePath: '${dir.path}/none.mp4',
          outPath: '${dir.path}/x.mp4',
          width: 360,
          height: 640,
          look: lookOf(),
        ),
      ),
      code(EngineErrorCode.decode),
    );

    // 5) 구운 파일이 재생기에서 세로로 열린다.
    final player = VideoPlayerController.file(File(plain.path));
    await player.initialize();
    say('PROBE: 재생기 ${player.value.size} ${player.value.duration.inMilliseconds}ms');
    expect(player.value.size.aspectRatio, closeTo(360 / 640, 0.02));
    await player.dispose();
    say('PROBE_DONE');
  }, timeout: const Timeout(Duration(minutes: 10)));

  // 큰 사진 JPEG 굽기 (ADR 0073): 폰 압축기(Android Bitmap.compress · iOS ImageIO)가 색·방향·크기를 그대로 두는가.
  testWidgets('JPEG 굽기', (tester) async {
    final dir = await getTemporaryDirectory();
    final jpeg = PigeonJpegEncoder();
    Matcher code(EngineErrorCode c) =>
        throwsA(isA<EngineException>().having((e) => e.code, 'code', c));

    // 네 칸 색 (가로가 더 긴 그림 — 가로세로가 바뀌면 크기에서 걸린다).
    const w = 640;
    const h = 480;
    const colors = [(230, 30, 40), (30, 200, 60), (40, 60, 220), (250, 250, 250)];
    final raw = File('${dir.path}/quad.rgba')
      ..writeAsBytesSync(
        paint(w, h, (x, y) => colors[(y < h ~/ 2 ? 0 : 2) + (x < w ~/ 2 ? 0 : 1)]).rgba,
      );

    Future<(ui.Image, int)> encodeAndRead(int quality, String name) async {
      final out = '${dir.path}/$name.jpg';
      await jpeg.encode(raw.path, width: w, height: h, quality: quality, outPath: out);
      final bytes = File(out).readAsBytesSync();
      expect(bytes.sublist(0, 2), [0xFF, 0xD8], reason: 'JPEG 머리');
      final frame = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
      return (frame.image, bytes.length);
    }

    final (image, big) = await encodeAndRead(95, 'q95');
    expect((image.width, image.height), (w, h));
    final px = (await image.toByteData())!.buffer.asUint8List();
    for (final (i, (r, g, b)) in colors.indexed) {
      final x = i.isEven ? w ~/ 4 : w * 3 ~/ 4;
      final y = i < 2 ? h ~/ 4 : h * 3 ~/ 4;
      final o = (y * w + x) * 4;
      say('PROBE: JPEG 칸 $i ${px.sublist(o, o + 3)} (원래 $r,$g,$b)');
      expect(px[o], closeTo(r, 12), reason: '칸 $i 빨강');
      expect(px[o + 1], closeTo(g, 12), reason: '칸 $i 초록');
      expect(px[o + 2], closeTo(b, 12), reason: '칸 $i 파랑');
    }
    image.dispose();

    // 화질 값이 먹는다: 낮은 화질은 더 작다.
    final (low, small) = await encodeAndRead(20, 'q20');
    low.dispose();
    say('PROBE: JPEG 화질 95 = $big 바이트, 20 = $small 바이트');
    expect(small, lessThan(big));

    // 틀린 입력은 거절한다 (앱은 Dart 로 다시 굽는다).
    final short = File('${dir.path}/short.rgba')..writeAsBytesSync(Uint8List(100));
    await expectLater(
      jpeg.encode(short.path, width: w, height: h, quality: 90, outPath: '${dir.path}/s.jpg'),
      code(EngineErrorCode.decode),
    );
    await expectLater(
      jpeg.encode(raw.path, width: 0, height: h, quality: 90, outPath: '${dir.path}/z.jpg'),
      code(EngineErrorCode.decode),
    );
    expect(File('${dir.path}/s.jpg').existsSync(), isFalse, reason: '못 구운 파일은 남기지 않는다');

    // 2400만 화소 한 장 시간 (흉내 폰이라 실제 폰보다 느리다 — 숫자만 남긴다).
    const bw = 5712;
    const bh = 4284;
    final row = Uint8List(bw * 4);
    for (var x = 0; x < bw; x++) {
      row.setAll(x * 4, [(x * 7) & 255, (x * 3) & 255, 128, 255]);
    }
    final sink = File('${dir.path}/big.rgba').openSync(mode: FileMode.write);
    for (var y = 0; y < bh; y++) {
      sink.writeFromSync(row);
    }
    sink.closeSync();
    final bigRaw = File('${dir.path}/big.rgba');
    final watch = Stopwatch()..start();
    await jpeg.encode(
      bigRaw.path,
      width: bw,
      height: bh,
      quality: 92,
      outPath: '${dir.path}/big.jpg',
    );
    final ms = watch.elapsedMilliseconds;
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      File('${dir.path}/big.jpg').readAsBytesSync(),
    );
    final desc = await ui.ImageDescriptor.encoded(buffer);
    say('PROBE: JPEG 2400만 ${desc.width}x${desc.height} $ms ms');
    expect((desc.width, desc.height), (bw, bh));
    desc.dispose();
    buffer.dispose();
    bigRaw.deleteSync();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
