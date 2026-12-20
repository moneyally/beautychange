import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';

/// 공유 바로가기 앱. 이름(wire)은 네이티브와 같다.
enum ShareTarget {
  kakaotalk,
  telegram,
  sms,
  whatsapp,
  messenger,
  instagram;

  static ShareTarget? fromWire(String s) => values.where((t) => t.name == s).firstOrNull;
}

abstract interface class Sharer {
  /// 이 기기에서 바로 보낼 수 있는 앱 (iOS 는 비어 있고 공유 창에 모두 뜬다).
  Future<List<ShareTarget>> installedTargets();

  /// [target] 이 없으면 시스템 공유 창.
  Future<bool> share(String path, {String mime = 'image/png', ShareTarget? target});
}

class PigeonSharer implements Sharer {
  new([ShareHostApi? api]) : _api = api ?? ShareHostApi();

  final ShareHostApi _api;

  @override
  Future<List<ShareTarget>> installedTargets() => guardEngine(() async {
    final ids = await _api.installedTargets();
    return [for (final id in ids) ?ShareTarget.fromWire(id)];
  });

  @override
  Future<bool> share(String path, {String mime = 'image/png', ShareTarget? target}) =>
      guardEngine(() => _api.share(path, mime, target?.name));
}
