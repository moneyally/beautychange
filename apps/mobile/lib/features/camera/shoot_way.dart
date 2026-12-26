import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 셔터를 톡 눌렀을 때 하는 일 (ADR 0063).
enum ShootWay {
  /// 사진 한 장 (꾹 누르면 동영상).
  photo,

  /// 앞으로 갔다 되돌아오는 짧은 영상.
  loop,

  /// 3초마다 저절로 네 장 → 네컷 틀로.
  four,

  /// 셔터에서 손을 떼고 찍는 동영상 (다시 누르면 끝).
  handsFree;

  String label(AppLocalizations l) => switch (this) {
    photo => l.shootPhoto,
    loop => l.shootLoop,
    four => l.shootFour,
    handsFree => l.shootHandsFree,
  };

  IconData get icon => switch (this) {
    photo => Icons.circle,
    loop => Icons.all_inclusive,
    four => Icons.space_dashboard_outlined,
    handsFree => Icons.stop_circle_outlined,
  };

  /// 셔터 위 한 줄 안내. [every] = 네컷이 한 장마다 세는 초.
  String hint(AppLocalizations l, {required int every}) => switch (this) {
    photo => l.cameraVideoHint,
    loop => l.shootLoopHint,
    four => l.shootFourHint(every),
    handsFree => l.shootHandsFreeHint,
  };
}

/// 네컷에서 한 장마다 세는 시간 (타이머를 켜 두었으면 그 시간).
const fourCutEvery = 3;
const fourCuts = 4;

/// 네컷을 찍는 동안 위에 보이는 네 칸: 찍은 칸은 사진, 찍을 칸은 테두리.
class FourCutStrip extends StatelessWidget {
  const new({super.key, required this.shots});

  /// 지금까지 찍은 사진 경로.
  final List<String> shots;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      liveRegion: true,
      label: AppLocalizations.of(context).shootFourLeft(shots.length, fourCuts),
      child: Row(
        key: const ValueKey('camera.four'),
        mainAxisSize: MainAxisSize.min,
        spacing: BcSpace.xs,
        children: [
          for (var i = 0; i < fourCuts; i++)
            Container(
              width: BcSpace.xxxl,
              height: BcSpace.xxxl * 4 / 3,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: p.camera.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(BcRadius.sm),
                border: Border.all(
                  color: p.onCamera.withValues(alpha: i <= shots.length ? 1 : 0.45),
                  width: i == shots.length ? 2 : 1,
                ),
              ),
              child: i < shots.length
                  ? Image.file(File(shots[i]), fit: BoxFit.cover, cacheWidth: 160)
                  : null,
            ),
        ],
      ),
    );
  }
}
