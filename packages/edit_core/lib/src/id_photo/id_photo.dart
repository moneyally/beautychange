import 'dart:math' as math;

/// 증명사진 계산 (설계 `docs/design/ID_PHOTO_PLAN.md`). 규격 값의 원본은 `ssot/id_photos.yaml`.

/// 이 용도에서 사진을 어디까지 손대도 되나.
enum IdPhotoEdit {
  /// 제출용: 자르기만. 배경 바꾸기·보정·AI 는 접수처가 받지 않는다 (외교부 여권안내).
  cropOnly,

  /// 이력서·프로필: 배경색·보정까지.
  full,
}

/// 규격 하나.
class IdPhotoSpec {
  const new({
    required this.id,
    required this.section,
    required this.widthMm,
    required this.heightMm,
    required this.headMinMm,
    required this.headMaxMm,
    required this.edit,
  });

  final String id;
  final String section;
  final double widthMm;
  final double heightMm;

  /// 머리 길이 (정수리~턱) 범위.
  final double headMinMm;
  final double headMaxMm;
  final IdPhotoEdit edit;

  /// 같은 규격에서 사진 안으로만 자르는 규칙.
  IdPhotoSpec get insideOnly => IdPhotoSpec(
    id: id,
    section: section,
    widthMm: widthMm,
    heightMm: heightMm,
    headMinMm: headMinMm,
    headMaxMm: headMaxMm,
    edit: IdPhotoEdit.cropOnly,
  );

  double get aspect => widthMm / heightMm;
  double get headTargetMm => (headMinMm + headMaxMm) / 2;

  /// [dpi] 로 뽑을 때 픽셀 수. 여권 300dpi = 413×531 (외교부 권장과 같다).
  ({int width, int height}) pixels(int dpi) =>
      (width: (widthMm / 25.4 * dpi).round(), height: (heightMm / 25.4 * dpi).round());
}

/// 원본 사진 위의 머리 자리 (픽셀).
class IdHead {
  const new({required this.crownY, required this.chinY, required this.centerX, double? hairTop})
    : hairTop = hairTop ?? crownY;

  /// 정수리 (머리카락 부피는 뺀 자리).
  final double crownY;
  final double chinY;
  final double centerX;

  /// 머리카락 꼭대기. 올림머리·볼륨 머리는 정수리보다 한참 위다.
  final double hairTop;

  double get length => chinY - crownY;
}

/// 원본에서 자를 칸 (픽셀). 사진 밖으로 나갈 수 있다 — 그때는 배경을 채울 수 있는 용도만 된다.
class IdCrop {
  const new(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  bool inside(double w, double h) =>
      left >= -0.5 && top >= -0.5 && right <= w + 0.5 && bottom <= h + 0.5;

  /// 이 칸으로 잘랐을 때 머리 길이 (mm).
  double headMm(IdHead head, IdPhotoSpec spec) => head.length / height * spec.heightMm;
}

/// 머리 위 여백 : 턱 아래 여백 = 4 : 6 (어깨가 조금 보이게).
const _topShare = 0.4;

/// 올림머리를 다 넣을 때: 머리카락 위 여백(mm), 턱 아래에 남기고 싶은 몫과 꼭 남길 몫 (칸 높이 기준).
const _hairGapMm = 1.0;
const _belowWant = 0.2;
const _belowMin = 0.12;

/// 머리가 규격 한가운데 길이로 들어오게 자를 칸.
///
/// 제출용(자르기만)은 사진 밖을 채울 수 없으므로 사진 안으로 옮기고, 그래도 크면 사진에 맞게 줄인다.
/// 배경을 채울 수 있는 용도는 **머리 위로만** 사진 밖을 쓴다 — 옆·아래로 나가면 어깨가 잘린 채 떠 보인다.
///
/// [wholeHair] 면 올림머리가 잘리지 않게: 머리 길이 범위 안에서 칸을 키우고 위로 옮긴다. 정수리만 보는 제출용에는 안 쓴다.
IdCrop idPhotoCrop(
  IdPhotoSpec spec,
  IdHead head, {
  required double width,
  required double height,
  bool wholeHair = false,
}) {
  var h = head.length * spec.heightMm / spec.headTargetMm;
  if (spec.edit == IdPhotoEdit.full) {
    // 턱 아래 남은 만큼만. 모자라면 머리가 조금 커진다 (검사에서 알린다).
    h = math.min(h, head.length + math.max(0, height - head.chinY) / (1 - _topShare));
  }
  final w = h * spec.aspect;
  final gap = (h - head.length) * _topShare;
  var want = IdCrop(head.centerX - w / 2, head.crownY - gap, w, h);
  if (wholeHair && want.top > head.hairTop) {
    final most = math.max(h, head.length * spec.heightMm / spec.headMinMm);
    final need = (head.chinY - head.hairTop) / (1 - _belowWant - _hairGapMm / spec.heightMm);
    final tall = need.clamp(h, most);
    final top = math.max(
      head.hairTop - tall * _hairGapMm / spec.heightMm,
      head.chinY - tall * (1 - _belowMin),
    );
    want = IdCrop(head.centerX - tall * spec.aspect / 2, top, tall * spec.aspect, tall);
  }
  return fitIdCrop(spec, want, width: width, height: height);
}

/// 손으로 옮긴 칸도 같은 규칙으로 사진에 맞춘다.
IdCrop fitIdCrop(IdPhotoSpec spec, IdCrop c, {required double width, required double height}) {
  if (spec.edit == IdPhotoEdit.cropOnly) return keepInside(c, width: width, height: height);
  // 머리 위로는 칸 높이만큼까지 비워 둘 수 있다.
  final up = c.height;
  final moved = keepInside(
    IdCrop(c.left, c.top + up, c.width, c.height),
    width: width,
    height: height + up,
  );
  return IdCrop(moved.left, moved.top - up, moved.width, moved.height);
}

/// [c] 를 비율 그대로 사진 안으로. 크면 가운데를 지키며 줄이고, 삐져나오면 옮긴다.
IdCrop keepInside(IdCrop c, {required double width, required double height}) {
  final k = math.min(1, math.min(width / c.width, height / c.height));
  final w = c.width * k;
  final h = c.height * k;
  final cx = c.left + c.width / 2;
  final cy = c.top + c.height / 2;
  // 줄인 폭이 소수 끝자리에서 사진보다 커질 수 있다 (clamp 는 위 끝이 음수면 오류).
  return IdCrop(
    (cx - w / 2).clamp(0, math.max(0, width - w)),
    (cy - h / 2).clamp(0, math.max(0, height - h)),
    w,
    h,
  );
}

/// 얼굴 윤곽에서 머리 자리를 어림한다. 눈은 머리(정수리~턱)의 한가운데쯤에 있다.
/// [hairTop] = 사람 마스크의 꼭대기 (머리카락 부피 포함) — 정수리는 그보다 위일 수 없다.
IdHead estimateIdHead({
  required double eyeY,
  required double chinY,
  required double centerX,
  double? hairTop,
}) {
  final guess = chinY - 2 * (chinY - eyeY);
  final top = hairTop == null || hairTop > eyeY ? guess : math.max(guess, hairTop);
  return IdHead(
    crownY: top,
    chinY: chinY,
    centerX: centerX,
    hairTop: hairTop == null ? null : math.min(top, hairTop),
  );
}

/// 규격 검사에서 걸린 것. 저장을 막지는 않는다 — 마지막 판단은 접수처가 한다.
enum IdPhotoIssue {
  headTooSmall,
  headTooBig,
  backgroundNotWhite,
  backgroundUneven,
  notFacing,
  lowDetail,
}

/// 배경 밝기 재기 (0~255). [mean] 은 가장 어두운 색 채널의 평균 — 누런 벽·하늘색 벽도 '흰색 아님'으로 잡는다.
class IdBackground {
  const new({required this.mean, required this.spread});

  final double mean;

  /// 표준 편차. 그림자·무늬가 있으면 커진다.
  final double spread;

  static const whiteMin = 200.0;
  static const spreadMax = 18.0;
}

/// [yaw] 는 고개를 옆으로 돌린 정도 (0 = 정면, 도).
Set<IdPhotoIssue> checkIdPhoto(
  IdPhotoSpec spec, {
  required IdCrop crop,
  required IdHead head,
  required int dpi,
  IdBackground? background,
  double? yaw,
}) {
  // 0.05mm 까지는 반올림으로 본다.
  const eps = 0.05;
  final mm = crop.headMm(head, spec);
  return {
    if (mm < spec.headMinMm - eps) IdPhotoIssue.headTooSmall,
    if (mm > spec.headMaxMm + eps) IdPhotoIssue.headTooBig,
    if (background != null && spec.edit == IdPhotoEdit.cropOnly) ...{
      if (background.mean < IdBackground.whiteMin) IdPhotoIssue.backgroundNotWhite,
      if (background.spread > IdBackground.spreadMax) IdPhotoIssue.backgroundUneven,
    },
    if (yaw != null && yaw.abs() > maxYaw) IdPhotoIssue.notFacing,
    if (!enoughDetail(spec, crop, dpi)) IdPhotoIssue.lowDetail,
  };
}

/// 정면으로 보는 고개 각도 (도).
const maxYaw = 8.0;

/// 원본 픽셀이 [dpi] 로 뽑기에 넉넉한가. 모자라면 늘려 봐야 흐리기만 하다.
bool enoughDetail(IdPhotoSpec spec, IdCrop crop, int dpi) =>
    crop.height >= spec.pixels(dpi).height * 0.9;

/// 인화지 한 장에 놓을 자리 (픽셀, 세로로 긴 종이).
class IdSheet {
  const new({
    required this.width,
    required this.height,
    required this.cellWidth,
    required this.cellHeight,
    required this.turned,
    required this.cells,
  });

  final int width;
  final int height;

  /// 놓인 모양의 칸 크기 ([turned] 면 사진을 눕힌 것).
  final int cellWidth;
  final int cellHeight;
  final bool turned;
  final List<({int left, int top})> cells;
}

/// 4×6인치 인화지에 되도록 많이. 눕히는 게 더 들어가면 눕힌다. 가위질할 틈 [gapMm], 가장자리 [marginMm].
IdSheet idPhotoSheet(IdPhotoSpec spec, {int dpi = 300, double gapMm = 2, double marginMm = 3}) {
  final px = spec.pixels(dpi);
  final paperW = 4 * dpi;
  final paperH = 6 * dpi;
  final gap = (gapMm / 25.4 * dpi).round();
  final margin = (marginMm / 25.4 * dpi).round();
  IdSheet lay(int w, int h, {required bool turned}) {
    final cols = math.max(0, (paperW - 2 * margin + gap) ~/ (w + gap));
    final rows = math.max(0, (paperH - 2 * margin + gap) ~/ (h + gap));
    final left = (paperW - (cols * w + (cols - 1) * gap)) ~/ 2;
    final top = (paperH - (rows * h + (rows - 1) * gap)) ~/ 2;
    return IdSheet(
      width: paperW,
      height: paperH,
      cellWidth: w,
      cellHeight: h,
      turned: turned,
      cells: [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++) (left: left + c * (w + gap), top: top + r * (h + gap)),
      ],
    );
  }

  final up = lay(px.width, px.height, turned: false);
  final side = lay(px.height, px.width, turned: true);
  return side.cells.length > up.cells.length ? side : up;
}
