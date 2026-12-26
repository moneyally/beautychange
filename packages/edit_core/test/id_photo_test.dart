import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

const passport = IdPhotoSpec(
  id: 'passport',
  section: 'official',
  widthMm: 35,
  heightMm: 45,
  headMinMm: 32,
  headMaxMm: 36,
  edit: IdPhotoEdit.cropOnly,
);
const resume = IdPhotoSpec(
  id: 'resume',
  section: 'free',
  widthMm: 30,
  heightMm: 40,
  headMinMm: 24,
  headMaxMm: 28,
  edit: IdPhotoEdit.full,
);

void main() {
  test('여권 300dpi 는 외교부 권장 413×531, 3×4 는 354×472', () {
    expect(passport.pixels(300), (width: 413, height: 531));
    expect(resume.pixels(300), (width: 354, height: 472));
    expect(passport.pixels(600), (width: 827, height: 1063));
  });

  test('넉넉한 사진이면 머리가 규격 한가운데 길이로, 좌우 가운데에 온다', () {
    const head = IdHead(crownY: 700, chinY: 1380, centerX: 1000);
    final c = idPhotoCrop(passport, head, width: 2000, height: 3000);
    expect(c.width / c.height, closeTo(35 / 45, 1e-9));
    expect(c.headMm(head, passport), closeTo(34, 1e-9));
    expect(c.left + c.width / 2, closeTo(1000, 1e-9));
    expect(head.crownY - c.top, lessThan(c.bottom - head.chinY), reason: '턱 아래가 더 넓다');
    expect(checkIdPhoto(passport, crop: c, head: head, dpi: 300), isEmpty);
  });

  test('제출용은 사진 밖으로 안 나간다: 옮겨도 안 되면 줄이고, 머리가 크다고 알린다', () {
    const near = IdHead(crownY: 5, chinY: 685, centerX: 500);
    final moved = idPhotoCrop(passport, near, width: 1000, height: 1000);
    expect(moved.inside(1000, 1000), isTrue);
    expect(moved.headMm(near, passport), closeTo(34, 1e-9), reason: '옮기기만 했다');
    const tight = IdHead(crownY: 20, chinY: 960, centerX: 500);
    final cut = idPhotoCrop(passport, tight, width: 1000, height: 1000);
    expect(cut.inside(1000, 1000), isTrue);
    expect(cut.width / cut.height, closeTo(35 / 45, 1e-9));
    expect(
      checkIdPhoto(passport, crop: cut, head: tight, dpi: 300),
      contains(IdPhotoIssue.headTooBig),
    );
  });

  test('줄인 칸이 소수 끝자리에서 사진보다 커져도 자른다 (얼굴이 크게 찍힌 사진)', () {
    for (var i = 0; i < 20000; i++) {
      final width = const [1080.0, 2160.0, 3000.0, 3024.0, 3456.0][i % 5];
      final height = width * 4 / 3;
      final top = height * 0.03;
      final head = IdHead(
        crownY: top,
        chinY: top + height * (0.6 + 0.35 * (i * 0.618 % 1)),
        centerX: width / 2,
      );
      final c = idPhotoCrop(passport, head, width: width, height: height);
      expect(c.inside(width, height), isTrue, reason: '$i');
    }
  });

  test('배경을 채울 수 있는 용도는 머리 위로만 사진 밖을 쓴다', () {
    // 정수리가 사진 위에 거의 닿은 사진: 위를 채워 머리 길이를 지킨다.
    const top = IdHead(crownY: 10, chinY: 510, centerX: 800);
    final c = idPhotoCrop(resume, top, width: 1600, height: 1400);
    expect(c.top, lessThan(0));
    expect(c.headMm(top, resume), closeTo(26, 1e-9));
    expect(c.bottom, lessThanOrEqualTo(1400.5));
    // 턱 아래가 모자란 사진: 아래로 나가지 않고 머리가 커진다고 알린다.
    const close = IdHead(crownY: 100, chinY: 950, centerX: 800);
    final cut = idPhotoCrop(resume, close, width: 1600, height: 1000);
    expect(cut.bottom, lessThanOrEqualTo(1000.5));
    expect(cut.left, greaterThanOrEqualTo(-0.5));
    expect(checkIdPhoto(resume, crop: cut, head: close, dpi: 300), {IdPhotoIssue.headTooBig});
    // 손으로 옆·아래로 끌어도 사진 밖으로 안 나간다.
    final dragged = fitIdCrop(
      resume,
      const IdCrop(5000, 5000, 300, 400),
      width: 1600,
      height: 1000,
    );
    expect((dragged.right, dragged.bottom), (1600, 1000));
  });

  test('머리 어림: 눈이 한가운데, 머리카락 꼭대기보다 위로는 안 간다', () {
    final h = estimateIdHead(eyeY: 500, chinY: 800, centerX: 400);
    expect(h.crownY, 200);
    expect(estimateIdHead(eyeY: 500, chinY: 800, centerX: 400, hairTop: 260).crownY, 260);
    expect(estimateIdHead(eyeY: 500, chinY: 800, centerX: 400, hairTop: 120).crownY, 200);
    expect(
      estimateIdHead(eyeY: 500, chinY: 800, centerX: 400, hairTop: 700).crownY,
      200,
      reason: '마스크가 엉뚱하면 안 믿는다',
    );
  });

  test('이력서는 올림머리를 자르지 않고, 턱 아래와 머리 길이 범위도 지킨다', () {
    // 실제 AI 결과(1024×1536)에서 잰 자리: 정수리 281, 머리카락 꼭대기 23, 턱 899.
    const bun = IdHead(crownY: 281, chinY: 899, centerX: 512, hairTop: 23);
    final plain = idPhotoCrop(resume, bun, width: 1024, height: 1536);
    expect(plain.top, greaterThan(bun.hairTop), reason: '정수리만 보면 잘린다');
    final c = idPhotoCrop(resume, bun, width: 1024, height: 1536, wholeHair: true);
    expect(c.top, lessThan(bun.hairTop));
    expect(c.headMm(bun, resume), greaterThanOrEqualTo(resume.headMinMm - 0.05));
    expect((c.bottom - bun.chinY) / c.height, greaterThan(0.12), reason: '턱 아래가 남는다');
    expect(c.width / c.height, closeTo(resume.aspect, 1e-9));
    // 배경을 채울 수 없을 때(찍은 그대로)도 사진 안에서 같은 결과.
    final inside = idPhotoCrop(resume.insideOnly, bun, width: 1024, height: 1536, wholeHair: true);
    expect(inside.top, inInclusiveRange(0, bun.hairTop));
    expect(inside.inside(1024, 1536), isTrue);
  });

  test('머리카락이 아무리 높아도 턱은 안 잘리고, 보통 머리는 그대로다', () {
    const tower = IdHead(crownY: 1000, chinY: 1600, centerX: 1000, hairTop: 100);
    final c = idPhotoCrop(resume, tower, width: 2000, height: 3000, wholeHair: true);
    expect((c.bottom - tower.chinY) / c.height, closeTo(0.12, 1e-6));
    const flat = IdHead(crownY: 1000, chinY: 1600, centerX: 1000, hairTop: 960);
    final a = idPhotoCrop(resume, flat, width: 2000, height: 3000, wholeHair: true);
    final b = idPhotoCrop(resume, flat, width: 2000, height: 3000);
    expect((a.left, a.top, a.width), (b.left, b.top, b.width));
  });

  test('배경이 어둡거나 색이 있으면·고르지 않으면·고개를 돌리면·작으면 하나씩 걸린다', () {
    const head = IdHead(crownY: 400, chinY: 1080, centerX: 1000);
    final c = idPhotoCrop(passport, head, width: 2000, height: 2000);
    Set<IdPhotoIssue> check({
      double mean = 235,
      double spread = 5,
      double yaw = 0,
      int dpi = 300,
    }) => checkIdPhoto(
      passport,
      crop: c,
      head: head,
      dpi: dpi,
      background: IdBackground(mean: mean, spread: spread),
      yaw: yaw,
    );
    expect(check(), isEmpty);
    expect(check(mean: 180), {IdPhotoIssue.backgroundNotWhite});
    expect(check(spread: 30), {IdPhotoIssue.backgroundUneven});
    expect(check(yaw: -15), {IdPhotoIssue.notFacing});
    expect(check(dpi: 600), {IdPhotoIssue.lowDetail}, reason: '900px 로는 600dpi 1063px 이 안 된다');
  });

  test('배경을 바꿀 수 있는 용도는 원본 배경을 따지지 않는다', () {
    const head = IdHead(crownY: 400, chinY: 1080, centerX: 1000);
    final c = idPhotoCrop(resume, head, width: 2000, height: 2000);
    const dark = IdBackground(mean: 30, spread: 60);
    expect(checkIdPhoto(resume, crop: c, head: head, dpi: 300, background: dark), isEmpty);
  });

  test('인화지: 겹치지 않고 종이 안에, 가장 많이 들어가는 방향으로', () {
    for (final spec in [passport, resume]) {
      final s = idPhotoSheet(spec);
      expect((s.width, s.height), (1200, 1800));
      expect(s.cells.length, greaterThanOrEqualTo(6), reason: spec.id);
      for (final (i, a) in s.cells.indexed) {
        expect(a.left, greaterThanOrEqualTo(35));
        expect(a.top, greaterThanOrEqualTo(35));
        expect(a.left + s.cellWidth, lessThanOrEqualTo(1200 - 35));
        expect(a.top + s.cellHeight, lessThanOrEqualTo(1800 - 35));
        for (final b in s.cells.skip(i + 1)) {
          final apart =
              (a.left - b.left).abs() >= s.cellWidth || (a.top - b.top).abs() >= s.cellHeight;
          expect(apart, isTrue);
        }
      }
    }
  });
}
