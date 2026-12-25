// 미리 구운 앱으로 device_test 를 돌리는 쪽 (flutter drive). 아이폰만 쓴다: tool/device/run.sh
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(timeout: const Duration(minutes: 50));
