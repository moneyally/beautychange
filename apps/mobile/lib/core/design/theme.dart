import 'package:beautychange/core/design/tokens.g.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 맨 위 시계·배터리 글자 색: 밝은 화면엔 어두운 글자, 어두운 화면엔 흰 글자.
/// 제목 줄(AppBar)이 있는 화면은 제목 줄이 스스로 정한다 — 이건 제목 줄이 없는 화면(홈·AI·작업)이 앞 화면 색을 물려받지 않게.
SystemUiOverlayStyle statusBarOn(Brightness background) {
  final ink = background == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarBrightness: background,
    statusBarIconBrightness: ink,
  );
}

/// 디자인 토큰(ssot/design_tokens.json)에서 테마를 만든다. 화면 코드는 색·크기 숫자를 직접 쓰지 않는다.
ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? BcColors.dark : BcColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.accentText,
    onSecondary: p.onAccent,
    error: p.danger,
    onError: p.onAccent,
    surface: p.surface,
    onSurface: p.textPrimary,
    onSurfaceVariant: p.textSecondary,
    outline: p.border,
    outlineVariant: p.border,
    surfaceContainerHighest: p.surfaceRaised,
    // 탭 표시줄·선택 칩이 쓰는 칸. 안 정하면 secondary 를 그대로 써서, 고른 탭 아이콘이 흰 알약 위 흰색이 돼 안 보였다.
    secondaryContainer: p.accentSoft,
    onSecondaryContainer: p.onAccentSoft,
    scrim: p.scrim,
  );
  TextStyle t(BcTypeSpec s, Color c) => TextStyle(
    fontFamily: BcFont.family,
    fontSize: s.size,
    height: s.height,
    fontWeight: s.weight,
    // 큰 제목만 살짝 좁힌다 (토큰 type.*.tracking). 본문은 글꼴 기본 그대로.
    letterSpacing: s.tracking == 0 ? null : s.tracking,
    color: c,
  );
  final text = TextTheme(
    headlineMedium: t(BcType.display, p.textPrimary),
    titleLarge: t(BcType.title, p.textPrimary),
    titleMedium: t(BcType.headline, p.textPrimary),
    bodyLarge: t(BcType.body, p.textPrimary),
    bodyMedium: t(BcType.body, p.textSecondary),
    labelLarge: t(BcType.button, p.textPrimary),
    labelMedium: t(BcType.label, p.textSecondary),
    bodySmall: t(BcType.caption, p.textTertiary),
  );
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.md));
  const minButton = Size(BcSize.touchTarget, BcSize.touchTarget);
  return ThemeData(
    useMaterial3: true,
    fontFamily: BcFont.family,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.canvas,
    textTheme: text,
    extensions: [BcTheme(p)],
    appBarTheme: AppBarTheme(
      backgroundColor: p.canvas,
      foregroundColor: p.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleMedium,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: minButton,
        shape: buttonShape,
        textStyle: text.labelLarge,
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: minButton,
        shape: buttonShape,
        textStyle: text.labelLarge,
        foregroundColor: p.textPrimary,
        side: BorderSide(color: p.border),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: minButton,
        textStyle: text.labelLarge,
        foregroundColor: p.textSecondary,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.canvas,
      indicatorColor: p.accentSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? p.onAccentSoft : p.textSecondary,
        ),
      ),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
      height: 64,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surfaceRaised,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(BcRadius.xl)),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      inactiveTrackColor: p.border,
      thumbColor: p.textPrimary,
      overlayShape: SliderComponentShape.noOverlay,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surface,
      // 고른 칩은 한눈에: 옅은 포인트 바탕 + 포인트 테두리 (흰색 대 연회색은 뭘 골랐는지 안 보였다).
      selectedColor: p.accentSoft,
      side: WidgetStateBorderSide.resolveWith(
        (s) => BorderSide(color: s.contains(WidgetState.selected) ? p.accent : p.border),
      ),
      labelStyle: text.labelMedium?.copyWith(
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onAccentSoft : p.textPrimary,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.pill)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.surfaceRaised,
      contentTextStyle: text.bodyLarge,
      actionTextColor: p.accentText,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.lg)),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.border,
      ),
    ),
  );
}

/// 토큰 팔레트를 위젯에서 꺼내 쓰는 테마 확장.
class BcTheme extends ThemeExtension<BcTheme> {
  const new(this.palette);

  final BcPalette palette;

  static BcPalette of(BuildContext context) =>
      Theme.of(context).extension<BcTheme>()?.palette ?? BcColors.dark;

  @override
  BcTheme copyWith({BcPalette? palette}) => BcTheme(palette ?? this.palette);

  @override
  BcTheme lerp(BcTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}
