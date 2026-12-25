import 'dart:ui' show Size;

/// 내 사진에서 오려 낸 스티커의 이름: `my-<만든 때>-<가로>x<세로>`.
/// 크기가 이름에 있어 그림을 풀기 전에도 사진 위 칸을 정할 수 있다.
abstract final class MySticker {
  static final _shape = RegExp(r'^my-\d{1,20}-(\d{1,4})x(\d{1,4})$');

  static String name(DateTime at, int width, int height) =>
      'my-${at.microsecondsSinceEpoch}-${width}x$height';

  static bool isMine(String? id) => sizeOf(id) != null;

  static Size? sizeOf(String? id) {
    final m = id == null ? null : _shape.firstMatch(id);
    if (m == null) return null;
    final (w, h) = (int.parse(m[1]!), int.parse(m[2]!));
    return w < 1 || h < 1 ? null : Size(w.toDouble(), h.toDouble());
  }
}
