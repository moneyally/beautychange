// 홈 배너 사진 굽기 (전체 시험에 안 들어감). 배너에 보이는 모습은 앱 기능을 실제로 입힌 결과다 — 따로 꾸민 그림이 아니다.
//   FACES_JSON=/path/faces3.json flutter test test_shots/home_banner_test.dart → test_shots/out/home_<이름>.png
//   그다음 1200×800 webp 로 바꿔 assets/brand/ 에 넣는다.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

FaceGeometry _geom(Map<String, dynamic> g) {
  List<Offset> p(String k) => [
    for (final v in (g[k] as List? ?? const [])) Offset((v as List)[0] as double, v[1] as double),
  ];
  return FaceGeometry(
    oval: p('oval'),
    leftEye: p('leftEye'),
    rightEye: p('rightEye'),
    mouth: p('mouth'),
    upperLip: p('upperLip'),
    leftBrow: p('leftBrow'),
    rightBrow: p('rightBrow'),
    noseBottom: p('noseBottom'),
    leftCheek: p('leftCheek'),
    rightCheek: p('rightCheek'),
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

/// 효과 공장(`factory.py setup`)이 재 둔 표면 점 + 그 사진의 살 지도.
Future<FaceGeometry> _meshOf(String dir, String photo) async {
  final pts = (jsonDecode(File('$dir/$photo.json').readAsStringSync()) as Map)['pts'] as List;
  final m = Float32List.fromList([
    for (final p in pts)
      for (final v in p as List) (v as num).toDouble(),
  ]);
  final codec = await ui.instantiateImageCodec(
    File('assets/ai_covers/$photo.webp').readAsBytesSync(),
  );
  final im = (await codec.getNextFrame()).image;
  final px = (await im.toByteData())!;
  return geometryOfMesh(
    m,
    patch: FacePatch.of(m, (x, y) {
      final i = ((y * im.height).floor() * im.width + (x * im.width).floor()) * 4;
      return (px.getUint8(i), px.getUint8(i + 1), px.getUint8(i + 2));
    }),
  );
}

class _Faces implements FaceLocator {
  new(this.faces);
  final List<FaceGeometry> faces;
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

typedef _Ops = List<(String, Map<String, Object>)>;

void main() {
  final path = Platform.environment['FACES_JSON'];
  final mesh = Platform.environment['MESH'];
  testWidgets('홈 배너 사진', skip: path == null && mesh == null, (tester) async {
    await tester.runAsync(() async {
      await FxLight.load();
      final shots = path == null
          ? const <Map<String, dynamic>>[]
          : (jsonDecode(File(path).readAsStringSync()) as List).cast<Map<String, dynamic>>();
      final dir = Directory.systemTemp.createTempSync('hb');
      Directory('test_shots/out').createSync(recursive: true);

      Future<void> banner(
        String name,
        String photo,
        _Ops ops, {
        String? effect,
        bool split = false,
        double face = 430,
      }) async {
        final Map<String, dynamic> shot;
        final List<FaceGeometry> faces;
        if (effect != null && mesh != null) {
          // 얼굴 효과 배너는 표면 점 478개로 (카메라와 같은 그림).
          shot = {'file': 'assets/ai_covers/$photo.webp'};
          faces = [await _meshOf(mesh, photo)];
        } else {
          if (shots.isEmpty) return;
          shot = shots.firstWhere((s) => (s['file'] as String).contains(photo));
          faces = [
            for (final f in shot['faces'] as List)
              _geom((f as Map)['geom'] as Map<String, dynamic>),
          ];
        }
        final ex = DartExporter(faces: FaceStore(_Faces(faces)));
        Future<ui.Image> run(_Ops ops) async {
          var stack = EditStack.empty;
          for (final (i, (type, params)) in ops.indexed) {
            stack = stack.apply(
              EditOp(id: '$i', type: type, params: params, createdAt: DateTime(2026, 12, 25)),
            );
          }
          final out = '${dir.path}/$name${ops.length}.png';
          await ex.export(
            ExportRequest(
              sourcePath: shot['file'] as String,
              plan: RenderPlan.build(stack),
              outPath: out,
              format: ImageFormat.png,
              maxLongEdge: 1152,
            ),
          );
          return (await (await ui.instantiateImageCodec(
            File(out).readAsBytesSync(),
          )).getNextFrame()).image;
        }

        final before = await run(const []);
        var after = ops.isEmpty ? before : await run(ops);
        final w = after.width.toDouble();
        final h = after.height.toDouble();
        if (effect != null) {
          final r = ui.PictureRecorder();
          final c = ui.Canvas(r)..drawImage(after, Offset.zero, Paint());
          final def = builtInFaceEffects.firstWhere((e) => e.id == effect);
          paintFaceFx(c, Size(w, h), faces, faceFxOf(def), t: 0.3);
          after = await r.endRecording().toImage(after.width, after.height);
        }
        final pts = [for (final f in faces) ...f.oval];
        final box = Rect.fromLTRB(
          pts.map((p) => p.dx).reduce(math.min) * w,
          pts.map((p) => p.dy).reduce(math.min) * h,
          pts.map((p) => p.dx).reduce(math.max) * w,
          pts.map((p) => p.dy).reduce(math.max) * h,
        );
        const size = Size(1200, 800);
        // 얼굴은 오른쪽(글자는 왼쪽), 넓은 화면에서 위아래가 잘려도 남는 높이에.
        final k = [
          face / box.height,
          (size.width - 860) / (w - box.center.dx),
          size.height / h, // 위아래가 비지 않게
        ].reduce(math.max);
        final top = (330 - box.center.dy * k).clamp(size.height - h * k, 0.0);
        final at = Rect.fromLTWH(860 - box.center.dx * k, top, w * k, h * k);
        final rec = ui.PictureRecorder();
        final c = ui.Canvas(rec);
        final hq = Paint()..filterQuality = FilterQuality.high;
        // 왼쪽 빈 곳: 같은 사진을 거울처럼 이어 크게 흐린다.
        c
          ..saveLayer(
            Offset.zero & size,
            Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 140, sigmaY: 140),
          )
          ..drawImageRect(after, Offset.zero & Size(w, h), at, hq)
          ..save()
          ..translate(at.left * 2, 0)
          ..scale(-1, 1)
          ..drawImageRect(after, Offset.zero & Size(w, h), at, hq)
          ..restore()
          ..restore()
          // 사진 왼쪽 가장자리는 흐린 바탕에 녹인다.
          ..saveLayer(Offset.zero & size, Paint())
          ..drawImageRect(after, Offset.zero & Size(w, h), at, hq);
        if (split) {
          final x = at.left + box.center.dx * k;
          c
            ..save()
            ..clipRect(Rect.fromLTRB(0, 0, x, size.height))
            ..drawImageRect(before, Offset.zero & Size(w, h), at, hq)
            ..restore()
            ..drawRect(
              Rect.fromCenter(center: Offset(x, 400), width: 5, height: 800),
              Paint()..color = const Color(0xFFFFFFFF),
            );
        }
        c
          ..drawRect(
            Offset.zero & size,
            Paint()
              ..blendMode = BlendMode.dstIn
              ..shader = ui.Gradient.linear(
                Offset(math.max(at.left, 0), 0),
                Offset(math.max(at.left, 0) + 160, 0),
                const [Color(0x00000000), Color(0xFF000000)],
              ),
          )
          ..restore();
        final out = await rec.endRecording().toImage(1200, 800);
        final png = await out.toByteData(format: ui.ImageByteFormat.png);
        File('test_shots/out/home_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      }

      await banner(
        'makeup',
        'wide_bob',
        [
          ('makeup.look', {'look': 'glam', 'amount': 90}),
        ],
        split: true,
        face: 520,
      );
      await banner('effects', 'flash_night_selfie', const [], effect: 'heart_sun');
      await banner('film', 'film_couple', [
        ('filter.lut', {'filter': 'film_gold', 'amount': 90}),
      ], face: 400);
      await banner('scene', 'wide_snow', const []);
      await banner('beauty', 'wide_bun', [
        ('beauty.auto', {'amount': 60}),
      ], face: 400);
    });
  });
}
