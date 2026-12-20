import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects);

  group('얼굴 효과 카탈로그', () {
    test('id 는 겹치지 않고 모든 묶음에 효과가 있다', () {
      expect(builtInFaceEffects.map((e) => e.id).toSet().length, builtInFaceEffects.length);
      for (final g in builtInFaceEffectGroups) {
        expect(catalog.inGroup(g.id), isNotEmpty, reason: g.id);
      }
    });

    test('판다 글리터는 글리터 재질과 반짝이를 함께 쓴다', () {
      final panda = catalog.byId('panda_glitter')!;
      expect(panda.group, 'animal');
      expect(panda.glitter, greaterThan(0));
      expect(panda.sparkle, isTrue);
      expect(panda.anchors, contains(FaceAnchor.headTop));
    });

    test('안경 글리터는 코등과 귀에 붙고 얼굴 메시로 다리를 가린다', () {
      for (final id in ['glasses_round_glitter', 'glasses_heart_glitter']) {
        final g = catalog.byId(id)!;
        expect(g.isGlasses, isTrue, reason: id);
        expect(g.anchors, containsAll([FaceAnchor.noseBridge, FaceAnchor.ears]), reason: id);
        expect(g.faceMeshOcclusion, isTrue, reason: id);
        expect(g.glitter, greaterThan(0), reason: id);
      }
    });

    test('3D 효과는 모두 얼굴 메시 가림을 쓴다', () {
      for (final e in builtInFaceEffects.where((e) => e.render == FaceEffectRender.anchored3d)) {
        expect(e.faceMeshOcclusion, isTrue, reason: e.id);
      }
    });

    test('실제 안경을 쓴 얼굴에는 가상 안경을 고를 수 없다', () {
      final withGlasses = catalog.forFace(wearsGlasses: true);
      expect(withGlasses.where((e) => e.isGlasses), isEmpty);
      expect(withGlasses, contains(catalog.byId('panda_glitter')));
      expect(catalog.forFace(wearsGlasses: false).length, builtInFaceEffects.length);
    });

    test('무료 효과가 충분히 있다', () {
      expect(
        builtInFaceEffects.where((e) => e.tier == ToolTier.free).length,
        greaterThanOrEqualTo(8),
      );
    });

    test('효과 도구가 레지스트리에 있다', () {
      final registry = ToolRegistry(builtInTools);
      expect(registry.contains('overlay.face_sticker'), isTrue);
      expect(registry.contains('overlay.glasses'), isTrue);
      expect(registry.contains('effect.sparkle'), isTrue);
      expect(registry.contains('makeup.glitter'), isTrue);
    });
  });
}
