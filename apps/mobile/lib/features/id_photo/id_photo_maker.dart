import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:beautychange/features/id_photo/id_photo_pixels.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 배경 고르기. [original] 은 찍힌 그대로.
enum IdBackdrop {
  white(0xFFFFFF),
  gray(0xEDEFF2),
  sky(0xCFE3F5),
  pink(0xF8E1E6),
  original(null);

  new(this.color);

  final int? color;
}

/// 사진 한 장에서 찾아 둔 것 (용도·배경을 바꿔도 다시 찾지 않는다). 자리는 전부 0~1.
class IdSubject {
  const new({
    required this.path,
    required this.width,
    required this.height,
    required this.head,
    required this.turn,
    required this.mask,
    this.cutAtTop = false,
  });

  final String path;

  /// 바로 세운 원본 픽셀.
  final int width;
  final int height;

  /// 원본 픽셀 기준.
  final IdHead head;

  /// 고개가 돌아가거나 기운 정도 (도).
  final double turn;
  final PersonMask? mask;

  /// 머리가 사진 위에서 잘렸다 → 머리 위를 채우면 칼로 자른 듯 보이므로 사진 안에서만 자른다.
  final bool cutAtTop;

  /// 지금 고른 용도·배경에서 지킬 자르기 규칙. 채울 색이 없거나 채우면 안 되면 사진 안에서만.
  IdPhotoSpec ruleFor(IdPhotoSpec spec, IdBackdrop backdrop) =>
      cutAtTop || mask == null || backdrop == IdBackdrop.original ? spec.insideOnly : spec;

  /// 자동 자리.
  IdCrop autoCrop(IdPhotoSpec spec, IdBackdrop backdrop) => idPhotoCrop(
    ruleFor(spec, backdrop),
    head,
    width: width.toDouble(),
    height: height.toDouble(),
    wholeHair: spec.edit == IdPhotoEdit.full,
  );

  /// 손으로 옮긴 자리를 규칙에 맞춘다.
  IdCrop fit(IdPhotoSpec spec, IdBackdrop backdrop, IdCrop c) =>
      fitIdCrop(ruleFor(spec, backdrop), c, width: width.toDouble(), height: height.toDouble());
}

/// 얼굴 점으로 고개 각도를 어림한다: 옆으로 돌린 정도와 기운 정도 중 큰 쪽 (도).
double headTurn(FaceGeometry f, double w, double h) {
  ui.Offset px(ui.Offset o) => ui.Offset(o.dx * w, o.dy * h);
  final a = px(f.leftEyeCenter);
  final b = px(f.rightEyeCenter);
  final (l, r) = a.dx < b.dx ? (a, b) : (b, a);
  final eye = r - l;
  final d = eye.distance;
  if (d <= 0) return 0;
  final roll = math.atan2(eye.dy, eye.dx) * 180 / math.pi;
  if (f.noseBottom.isEmpty) return roll.abs();
  final nose = px(f.noseBottom.reduce((x, y) => x + y) / f.noseBottom.length.toDouble());
  // 두 눈 가운데에서 코가 눈 방향으로 얼마나 벗어났나. 코 높이는 눈 사이의 0.6배쯤.
  final mid = (l + r) / 2;
  final off = ((nose - mid).dx * eye.dx + (nose - mid).dy * eye.dy) / d;
  final yaw = math.atan(off / (0.6 * d)) * 180 / math.pi;
  return math.max(roll.abs(), yaw.abs());
}

/// 저장 결과.
sealed class IdSave {
  const new();
}

class IdSaved extends IdSave {
  const new(this.path, {required this.bytes, required this.inLibrary});
  final String path;
  final int bytes;
  final bool inLibrary;
}

/// 고른 용량 안에 못 넣었다.
class IdTooBig extends IdSave {
  const new();
}

class IdSaveFailed extends IdSave {
  const new();
}

/// 증명사진 만들기: 찾기 → 배경 → 자르기 → 저장. 미리보기와 저장이 같은 길을 쓴다.
class IdPhotoMaker {
  new({
    required this.faces,
    required this.segmenter,
    required this.export,
    required this.media,
    required this.dirs,
    this.segmentLimit = const Duration(seconds: 15),
  });

  final FaceStore faces;
  final PersonSegmenter segmenter;

  /// 사람 가르기를 기다리는 한도. 넘으면 배경 바꾸기 없이 연다 — 느린 기기에서 화면이 끝없이 멈춰 있지 않게.
  final Duration segmentLimit;

  /// 피부 보정을 입혀 파일로 (편집기 저장과 같은 엔진).
  final Future<void> Function(ExportRequest request) export;
  final MediaLibrary media;
  final Future<AppDirs> Function() dirs;

  static const previewLongEdge = 1280;

  /// 저장할 때 다듬는 그림의 긴 변 상한 (그 이상은 600dpi 증명사진에도 필요 없다).
  static const saveLongEdge = 3000;

  /// 얼굴·사람을 찾는다. 얼굴이 없으면 null.
  Future<IdSubject?> open(String path) async {
    final size = await photoSize(path);
    if (size == null) return null;
    final found = [
      for (final f in await faces.facesFor(path))
        if (f.usable) f,
    ];
    if (found.isEmpty) return null;
    // 여럿이면 가장 큰 얼굴.
    double tall(FaceGeometry f) => _bottom(f) - f.leftEyeCenter.dy;
    final face = found.reduce((a, b) => tall(a) >= tall(b) ? a : b);
    PersonMask? mask;
    final small = await decodePhoto(path, maxLongEdge: previewLongEdge);
    try {
      mask = await segmenter.segment(small).timeout(segmentLimit, onTimeout: () => null);
    } finally {
      small.dispose();
    }
    final eye = (face.leftEyeCenter + face.rightEyeCenter) / 2;
    final xs = [for (final p in face.oval) p.dx];
    final left = xs.reduce(math.min);
    final right = xs.reduce(math.max);
    final center = (left + right) / 2;
    final hair = mask?.topNear(center, (right - left) / 4);
    return IdSubject(
      path: path,
      width: size.width.round(),
      height: size.height.round(),
      head: estimateIdHead(
        eyeY: eye.dy * size.height,
        chinY: _bottom(face) * size.height,
        centerX: center * size.width,
        hairTop: hair == null ? null : hair * size.height,
      ),
      turn: headTurn(face, size.width, size.height),
      mask: mask,
      cutAtTop: hair != null && hair < 1.5 / mask!.height,
    );
  }

  static double _bottom(FaceGeometry f) => f.oval.map((p) => p.dy).reduce(math.max);

  /// 지금 사진에 입혀 둔 것 (세기마다 한 장). 배경을 바꾸거나 저장할 때 다시 굽지 않는다.
  final _retouched = <int, Future<String>>{};
  String? _retouchedFor;

  /// 피부 보정(원탭)을 먼저 입힌 사진 경로. 0 이면 원본 그대로.
  Future<String> retouched(String path, int amount) async {
    if (amount <= 0) return path;
    if (_retouchedFor != path) {
      _retouchedFor = path;
      _retouched.clear();
    }
    if (_retouched[amount] case final made?) {
      final out = await made;
      // '임시 파일 지우기' 로 없어졌으면 다시 만든다.
      if (File(out).existsSync()) return out;
      if (identical(_retouched[amount], made)) unawaited(_retouched.remove(amount));
      return await retouched(path, amount);
    }
    final made = _retouch(path, amount);
    _retouched[amount] = made;
    try {
      return await made;
    } on Object {
      if (identical(_retouched[amount], made)) _retouched.remove(amount)?.ignore();
      rethrow;
    }
  }

  Future<String> _retouch(String path, int amount) async {
    // 사진이 다르면 이름도 다르게 — 앞 사진의 늦은 굽기가 이 사진 파일을 덮지 않게.
    final photo = path.hashCode.toUnsigned(32).toRadixString(16);
    final out = '${(await (await dirs()).exports).path}/id_retouch_${photo}_$amount.png';
    final plan = RenderPlan.build(
      EditStack.empty.apply(
        EditOp(
          id: 'id_photo',
          type: 'beauty.auto',
          params: {'amount': amount},
          createdAt: DateTime.now(),
        ),
      ),
    );
    await export(
      ExportRequest(
        sourcePath: path,
        plan: plan,
        outPath: out,
        format: ImageFormat.png,
        maxLongEdge: saveLongEdge,
      ),
    );
    return out;
  }

  /// 배경까지 바꾼 전체 그림 (자르기 전). [longEdge] 는 필요한 만큼만 — 크면 느리기만 하다.
  Future<ui.Image> compose(
    IdSubject s,
    String path,
    IdBackdrop backdrop, {
    int longEdge = previewLongEdge,
  }) async {
    final image = await decodePhoto(path, maxLongEdge: longEdge);
    final mask = s.mask;
    final color = backdrop.color;
    if (mask == null || color == null) return image;
    final data = await image.toByteData();
    if (data == null) return image;
    final rgba = data.buffer.asUint8List();
    final w = image.width;
    final h = image.height;
    final out = await Isolate.run(
      () => replaceBackground(rgba, w, h, refineMask(mask, rgba, w, h), color),
    );
    image.dispose();
    return await _toImage(out, w, h);
  }

  /// 제출용 규격 검사에 쓰는 원본 배경 밝기.
  Future<IdBackground?> background(IdSubject s, IdCrop crop) async {
    final mask = s.mask;
    if (mask == null) return null;
    final image = await decodePhoto(s.path, maxLongEdge: previewLongEdge);
    try {
      final data = await image.toByteData();
      if (data == null) return null;
      final k = image.width / s.width;
      return measureBackground(
        data.buffer.asUint8List(),
        image.width,
        image.height,
        mask,
        IdCrop(crop.left * k, crop.top * k, crop.width * k, crop.height * k),
      );
    } finally {
      image.dispose();
    }
  }

  /// 규격 크기 그대로의 픽셀.
  Future<Uint8List> _crop(
    IdSubject s,
    IdPhotoSpec spec,
    IdCrop crop,
    IdBackdrop backdrop,
    int dpi, {
    required int retouch,
  }) async {
    final px = spec.pixels(dpi);
    // 자를 칸이 규격 픽셀이 될 만큼만 푼다.
    final need = math.max(s.width, s.height) * px.height / crop.height;
    final path = await retouched(s.path, spec.edit == IdPhotoEdit.full ? retouch : 0);
    final whole = await compose(
      s,
      path,
      spec.edit == IdPhotoEdit.full ? backdrop : IdBackdrop.original,
      longEdge: need.ceil().clamp(1, saveLongEdge),
    );
    try {
      final rec = ui.PictureRecorder();
      paintIdPhoto(
        ui.Canvas(rec),
        ui.Size(px.width.toDouble(), px.height.toDouble()),
        whole,
        s,
        crop,
        backdrop,
        // 칸이 사진 안에 다 들어 있으면 바탕을 안 깐다 — 덜 그려진 칸이 흰 바탕에 묻혀 '정상'으로 보이지 않게.
        fill:
            crop.left < 1 ||
            crop.top < 1 ||
            crop.left + crop.width > s.width - 1 ||
            crop.top + crop.height > s.height - 1,
      );
      final out = await rec.endRecording().toImage(px.width, px.height);
      final data = await out.toByteData();
      out.dispose();
      return data!.buffer.asUint8List();
    } finally {
      whole.dispose();
    }
  }

  /// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다 (저장 함수 안에서 열면 이 객체까지 딸려 가 막힌다).
  static Future<Uint8List?> _encode(
    Uint8List rgba,
    ({int width, int height}) px,
    IdPhotoSpec spec, {
    required int dpi,
    required int maxKb,
    required bool sheet,
  }) => Isolate.run(() {
    if (!sheet) return encodeIdJpeg(rgba, px.width, px.height, dpi: dpi, maxKb: maxKb);
    final page = printSheet(idPhotoSheet(spec, dpi: dpi), rgba, px.width, px.height);
    return encodeIdJpeg(page.rgba, page.width, page.height, dpi: dpi);
  });

  /// 저장. [sheet] 면 4×6인치 인화용 한 장.
  Future<IdSave> save(
    IdSubject s,
    IdPhotoSpec spec,
    IdCrop crop, {
    required IdBackdrop backdrop,
    required int dpi,
    required int maxKb,
    required int retouch,
    required bool sheet,
    required bool toLibrary,
    required String album,
  }) async {
    try {
      final px = spec.pixels(dpi);
      final rgba = await solidPixels(
        () => _crop(s, spec, crop, backdrop, dpi, retouch: retouch),
        source: s.path,
      );
      final bytes = await _encode(rgba, px, spec, dpi: dpi, maxKb: maxKb, sheet: sheet);
      if (bytes == null) return const IdTooBig();
      final dir = await (await dirs()).exports;
      final name = 'id_${spec.id}_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final file = await File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
      var inLibrary = false;
      if (toLibrary) {
        try {
          await media.save(file.path, album: album);
          inLibrary = true;
        } on EngineException {
          inLibrary = false;
        }
      }
      return IdSaved(file.path, bytes: bytes.length, inLibrary: inLibrary);
    } on Object {
      return const IdSaveFailed();
    }
  }
}

/// 자를 칸 [crop] 을 [size] 에 그린다 (미리보기·저장 공통). [whole] 은 크기만 다른 같은 사진.
/// [fill] 을 끄면 사진 밖을 배경색으로 채우지 않는다 (저장할 때 덜 그려진 칸을 알아보려고).
void paintIdPhoto(
  ui.Canvas canvas,
  ui.Size size,
  ui.Image whole,
  IdSubject s,
  IdCrop crop,
  IdBackdrop backdrop, {
  bool fill = true,
}) {
  final k = size.height / crop.height;
  canvas
    ..save()
    ..clipRect(ui.Offset.zero & size);
  if (fill) {
    canvas.drawColor(ui.Color(0xFF000000 | (backdrop.color ?? 0xFFFFFF)), ui.BlendMode.src);
  }
  canvas
    ..drawImageRect(
      whole,
      ui.Rect.fromLTWH(0, 0, whole.width.toDouble(), whole.height.toDouble()),
      ui.Rect.fromLTWH(-crop.left * k, -crop.top * k, s.width * k, s.height * k),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    )
    ..restore();
}

Future<ui.Image> _toImage(Uint8List rgba, int w, int h) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(
    buffer,
    width: w,
    height: h,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

final idPhotoMakerProvider = Provider<IdPhotoMaker>(
  (ref) => IdPhotoMaker(
    faces: ref.watch(faceStoreProvider),
    segmenter: ref.watch(personSegmenterProvider),
    export: ref.watch(renderEngineProvider).export,
    media: ref.watch(mediaLibraryProvider),
    dirs: () => ref.read(appDirsProvider.future),
  ),
);
