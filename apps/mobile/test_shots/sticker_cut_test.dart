// 오려 내기 눈 확인 (전체 시험에 안 들어감).
//   IN=<폴더: 이름.rgba·이름.mask(256×256)·이름.txt(가로 세로)> flutter test --no-pub test_shots/sticker_cut_test.dart
import 'dart:io';

import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/sticker/cutout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final dir = Platform.environment['IN'];
  test('오려 내기', skip: dir == null, () {
    for (final f in Directory(dir!).listSync().whereType<File>()) {
      if (!f.path.endsWith('.txt')) continue;
      final base = f.path.substring(0, f.path.length - 4);
      final [w, h] = f.readAsStringSync().trim().split(' ').map(int.parse).toList();
      final px = File('$base.rgba').readAsBytesSync();
      final mask = PersonMask(256, 256, File('$base.mask').readAsBytesSync());
      final clock = Stopwatch()..start();
      final c = cutSticker(px, w, h, mask: mask)!;
      // 눈 확인용 기록.
      // ignore: avoid_print
      print('${base.split('/').last} ${c.width}x${c.height} ${clock.elapsedMilliseconds}ms');
      File('$base.png').writeAsBytesSync(
        img.encodePng(
          img.Image.fromBytes(
            width: c.width,
            height: c.height,
            bytes: c.rgba.buffer,
            numChannels: 4,
          ),
        ),
      );
    }
  });
}
