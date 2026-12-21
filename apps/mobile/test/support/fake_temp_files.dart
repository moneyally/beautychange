import 'package:beautychange/core/storage/temp_files.dart';

/// 크기만 돌려주고 지운 횟수를 센다 (위젯 시험의 가짜 시계 안에서는 실제 파일을 못 다룬다).
class FakeTempFiles implements TempFiles {
  new(this.bytes);

  int bytes;
  int clears = 0;

  @override
  Future<int> size() async => bytes;

  @override
  Future<void> clear() async {
    clears++;
    bytes = 0;
  }
}
