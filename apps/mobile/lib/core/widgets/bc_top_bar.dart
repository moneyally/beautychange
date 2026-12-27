import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_fade.dart';
import 'package:material_ui/material_ui.dart';

/// 모든 화면이 같이 쓰는 위쪽 줄 (ADR 0060). 선·그림자 없이 둥근 단추만 떠 있다.
///
/// - 왼쪽: 뒤로(‹) 또는 [onClose] 를 주면 닫기(✕). 탭 첫 화면엔 없다 (돌아갈 곳이 없다).
/// - 가운데: 짧은 제목. 탭 첫 화면은 [large] = 왼쪽 큰 제목.
/// - 오른쪽: 둥근 단추들. 저장은 늘 맨 오른쪽 검정 알약 ([BcSaveButton]).
class BcTopBar extends StatelessWidget implements PreferredSizeWidget {
  const new({
    super.key,
    this.title,
    this.onClose,
    this.closeKey,
    this.close = false,
    this.closeTooltip,
    this.actions = const [],
    this.bottom,
    this.large = false,
    this.fade = true,
    this.clear = false,
    this.leading,
  });

  final String? title;

  /// 닫기를 눌렀을 때. [close] 가 참인데 비어 있으면 지금은 못 닫는 상태 (저장 중).
  final VoidCallback? onClose;
  final Key? closeKey;

  /// 뒤로(‹) 대신 닫기(✕) — 만들던 것을 두고 나가는 화면.
  final bool close;
  final String? closeTooltip;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;
  final bool large;

  /// 밑으로 지나가는 내용이 위쪽 줄에서 부드럽게 사라진다. 사진을 꽉 채우는 화면은 끈다.
  final bool fade;

  /// 바탕 없이 떠 있기 (사진 위).
  final bool clear;

  /// 왼쪽 단추를 직접 (탭 첫 화면의 ≡ 서랍 열기 등). 주면 뒤로·닫기 대신 이것.
  final Widget? leading;

  @override
  Size get preferredSize => Size.fromHeight(BcSize.topBar + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final leading = this.leading != null
        ? this.leading!
        : close
        ? IconButton(
            key: closeKey,
            tooltip: closeTooltip ?? MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: onClose,
            icon: const Icon(Icons.close),
          )
        : canPop
        ? const BackButton()
        : null;
    Widget round(Widget child) => IconButtonTheme(
      data: IconButtonThemeData(style: bcRoundStyle(p)),
      child: child,
    );
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: BcSize.topBar,
      centerTitle: !large,
      backgroundColor: clear ? const Color(0x00000000) : p.canvas,
      titleSpacing: large ? BcSpace.xl : BcSpace.sm,
      leadingWidth: BcSpace.md + BcSize.touchTarget,
      leading: leading == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: BcSpace.md),
              child: Center(child: round(leading)),
            ),
      title: title == null
          ? null
          : Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: large ? text.headlineMedium : text.titleMedium,
            ),
      actions: [
        // 글씨를 아주 크게 써도 제목(기본 1.34배까지)과 같은 만큼만 커진다 — 좁은 폰에서 줄이 넘치지 않게.
        for (final a in actions)
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.34, child: round(a)),
        const SizedBox(width: BcSpace.md),
      ],
      flexibleSpace: fade && !clear
          ? CustomPaint(painter: BcFadePainter(p.canvas, below: true, height: BcSpace.md))
          : null,
      bottom: bottom,
    );
  }
}

/// 둥근 단추 모양 (ADR 0074): 바탕색 동그라미 + 얇은 선 + 아주 옅은 그림자 — 떠 있는 것처럼. 닿는 곳은 48.
ButtonStyle bcRoundStyle(BcPalette p) => IconButton.styleFrom(
  backgroundColor: p.canvas,
  disabledBackgroundColor: p.canvas,
  side: BorderSide(color: p.glassEdge),
  elevation: 2,
  shadowColor: p.shadow,
  foregroundColor: p.textPrimary,
  disabledForegroundColor: p.textTertiary.withValues(alpha: 0.45),
  fixedSize: const Size.square(BcSize.roundButton),
  minimumSize: const Size.square(BcSize.roundButton),
  padding: EdgeInsets.zero,
  iconSize: BcSize.toolIcon,
  shape: const CircleBorder(),
  tapTargetSize: MaterialTapTargetSize.padded,
);

/// 도구 판의 취소(회색 동그라미 ✕)·적용(검은 동그라미 ✓). 색만 봐도 어느 쪽이 남기는 단추인지 보이게.
ButtonStyle bcPanelStyle(BcPalette p, {required bool keep}) => bcRoundStyle(p).copyWith(
  backgroundColor: WidgetStatePropertyAll(keep ? p.textPrimary : p.surface),
  foregroundColor: WidgetStatePropertyAll(keep ? p.canvas : p.textPrimary),
  side: const WidgetStatePropertyAll(BorderSide.none),
  elevation: const WidgetStatePropertyAll(0),
  fixedSize: const WidgetStatePropertyAll(Size.square(BcSize.composerButton)),
  minimumSize: const WidgetStatePropertyAll(Size.square(BcSize.composerButton)),
);

/// 되돌리기·다시처럼 짝인 단추를 한 알약에 (위쪽 줄 오른쪽).
class BcButtonPair extends StatelessWidget {
  const new({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: BcSpace.xs),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: p.canvas,
          shape: StadiumBorder(side: BorderSide(color: p.glassEdge)),
          shadows: [BoxShadow(color: p.shadow, blurRadius: BcSpace.sm, offset: const Offset(0, 1))],
        ),
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: bcRoundStyle(p).copyWith(
              backgroundColor: const WidgetStatePropertyAll(Color(0x00000000)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              fixedSize: const WidgetStatePropertyAll(Size(BcSize.touchTarget, BcSize.roundButton)),
            ),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

/// 저장: 모든 만들기 화면의 맨 오른쪽 위, 같은 말·같은 모양 (검정 알약).
/// 저장하는 동안엔 너비가 그대로인 채 도는 표시만 (글이 길어져 옆 단추를 밀지 않게).
class BcSaveButton extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.busyLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  /// 저장하는 동안 읽어 주는 말.
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(BcSize.touchTarget + BcSpace.lg, BcSize.roundButton),
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: busy ? null : onPressed,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Visibility.maintain(visible: !busy, child: Text(label, maxLines: 1)),
          if (busy)
            Semantics(
              label: busyLabel,
              liveRegion: true,
              child: SizedBox.square(
                dimension: BcSpace.xl,
                child: CircularProgressIndicator(strokeWidth: 2, color: p.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}
