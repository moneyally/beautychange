import 'dart:io';

import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/main_try.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('써 보기용 앱은 PRO 가 열려 있고, 그냥 앱은 아니다', () {
    final trying = ProviderContainer(
      overrides: [entitlementsProvider.overrideWith(TryEntitlements.new)],
    );
    addTearDown(trying.dispose);
    expect(trying.read(entitlementsProvider).isPro, isTrue);
    final real = ProviderContainer();
    addTearDown(real.dispose);
    expect(real.read(entitlementsProvider).isPro, isFalse);
  });

  test('써 보기용 시작점은 앱의 다른 곳에서 불러오지 않는다 (출시판에 섞이지 않게)', () {
    final users = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && f.readAsStringSync().contains('main_try'));
    expect(users.map((f) => f.path), isEmpty);
  });
}
