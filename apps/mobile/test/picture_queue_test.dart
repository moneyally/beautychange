import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/core/widgets/picture_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// 뒤에서 만드는 그림 줄 (콜라주·여러 장 보정).
void main() {
  test('원하는 것이 계속 바뀌는 동안 가장 최근 그림을 보여 주고, 옛 그림은 쌓이지 않는다', () async {
    final made = <ui.Image>[];
    final steps = <Completer<void>>[];
    final q = PictureQueue<(String, int)>(
      make: (_) async {
        final step = Completer<void>();
        steps.add(step);
        await step.future;
        final rec = ui.PictureRecorder();
        ui.Canvas(rec).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
        final image = rec.endRecording().toImageSync(4, 4);
        made.add(image);
        return image;
      },
      keyOf: (x) => x,
      pathOf: (x) => x.$1,
      onChanged: () {},
      onFailed: (_) {},
    );
    // 하나가 다 될 때쯤이면 벌써 다음 세기를 원한다 (막대를 끄는 중).
    for (var v = 0; v < 6; v++) {
      q.want([('a', v), ('b', 0)]);
      await Future<void>.delayed(Duration.zero);
      q.want([('a', v + 1), ('b', 0)]);
      steps.last.complete();
      await Future<void>.delayed(Duration.zero);
      expect(identical(q.of(('a', v + 1)), made.last), isTrue);
      expect(made.where((i) => !i.debugDisposed), hasLength(1));
    }
    // 다 만들면 원한 것만 남는다.
    while (made.length < 8) {
      steps.last.complete();
      await Future<void>.delayed(Duration.zero);
    }
    expect(q.of(('b', 0)), isNotNull);
    expect(made.where((i) => !i.debugDisposed), hasLength(2));
    // 같은 사진을 두 칸에 다르게 넣었다: 다른 칸의 그림이 아니라 방금 바꾼 칸의 앞 그림을 보여 준다.
    q.want([('c', 0), ('c', 5)]);
    while (made.length < 10) {
      await Future<void>.delayed(Duration.zero);
      if (!steps.last.isCompleted) steps.last.complete();
    }
    q.want([('c', 0), ('c', 6)]);
    expect(identical(q.of(('c', 6)), made.last), isTrue);
    q.dispose();
    expect(made.where((i) => !i.debugDisposed), isEmpty);
  });
}
