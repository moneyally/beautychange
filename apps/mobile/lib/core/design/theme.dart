import 'package:beautychange/core/design/tokens.g.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 맨 위 시계·배터리 글자와 맨 아래 폰 단추 줄(안드로이드): 밝은 화면엔 흰 바탕에 어두운 글자, 어두운 화면엔 거꾸로.
/// 제목 줄(AppBar)이 있는 화면은 위쪽을 제목 줄이 스스로 정한다 — 이건 제목 줄이 없는 화면이 앞 화면 색을 물려받지 않게.
/// 아래 줄을 안 정하면 안드로이드가 시커멓게 칠한다 (오너 갤럭시, 2026-12-26). [bottom] 은 위와 아래 바탕이 다를 때만.
SystemUiOverlayStyle systemBarsOn(Brightness background, {Brightness? bottom}) {
  Brightness ink(Brightness b) => b == Brightness.dark ? Brightness.light : Brightness.dark;
  final foot = bottom ?? background;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarBrightness: background,
    statusBarIconBrightness: ink(background),
    systemNavigationBarColor: (foot == Brightness.dark ? BcColors.dark : BcColors.light).canvas,
    systemNavigationBarIconBrightness: ink(foot),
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
  TextStyle t(BcTypeSpec s, Color c, {bool heading = false}) => TextStyle(
    // 큰 제목만 명조 (ADR 0074). 명조에 없는 글자는 본문 글꼴로 그린다.
    fontFamily: heading ? BcFont.heading : BcFont.family,
    fontFamilyFallback: heading ? const [BcFont.family] : null,
    fontSize: s.size,
    height: s.height,
    fontWeight: heading ? BcFont.headingWeight : s.weight,
    // 큰 제목만 살짝 좁힌다 (토큰 type.*.tracking). 본문은 글꼴 기본 그대로.
    letterSpacing: s.tracking == 0 ? null : s.tracking,
    color: c,
  );
  final text = TextTheme(
    headlineMedium: t(BcType.display, p.textPrimary, heading: true),
    // 이름이 달라도 크기는 토큰 일곱 가지뿐 (안 정하면 기본 글자 크기가 섞여 들쭉날쭉했다).
    headlineSmall: t(BcType.display, p.textPrimary, heading: true),
    titleSmall: t(BcType.button, p.textPrimary),
    labelSmall: t(BcType.caption, p.textSecondary),
    titleLarge: t(BcType.title, p.textPrimary),
    titleMedium: t(BcType.headline, p.textPrimary),
    bodyLarge: t(BcType.body, p.textPrimary),
    bodyMedium: t(BcType.body, p.textSecondary),
    labelLarge: t(BcType.button, p.textPrimary),
    labelMedium: t(BcType.label, p.textSecondary),
    bodySmall: t(BcType.caption, p.textTertiary),
  );
  // 누르는 단추는 모두 알약 (ADR 0060).
  const buttonShape = StadiumBorder();
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(BcRadius.lg),
    borderSide: BorderSide.none,
  );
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
        // 검정 알약 (어두운 화면에선 흰 알약). 분홍은 로고 점·진행·녹화에만 (ADR 0074).
        backgroundColor: p.textPrimary,
        foregroundColor: p.canvas,
        disabledBackgroundColor: p.surface,
        disabledForegroundColor: p.textTertiary,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: minButton,
        shape: buttonShape,
        textStyle: text.labelLarge,
        // 선 대신 옅은 회색 알약: 검정 알약 옆의 두 번째 단추.
        backgroundColor: p.surface,
        foregroundColor: p.textPrimary,
        side: BorderSide.none,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: minButton,
        textStyle: text.labelLarge,
        foregroundColor: p.textSecondary,
      ),
    ),
    // 뒤로 = 얇은 꺾쇠 하나로 (아이폰·안드로이드 같은 모양).
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          const Icon(Icons.arrow_back_ios_new_rounded, size: BcSize.backIcon),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.xxs),
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w400),
      iconColor: p.textPrimary,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.surface,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: p.textPrimary, width: 1.5)),
      errorBorder: field.copyWith(borderSide: BorderSide(color: p.danger)),
      focusedErrorBorder: field.copyWith(borderSide: BorderSide(color: p.danger, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.lg),
      hintStyle: text.bodyLarge?.copyWith(color: p.textTertiary),
      labelStyle: text.bodyLarge?.copyWith(color: p.textTertiary),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide.none),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        minimumSize: const WidgetStatePropertyAll(minButton),
        // 고른 칸 = 먹색 (ADR 0074, 분홍은 로고 점·진행·녹화만).
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.textPrimary : p.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.canvas : p.textSecondary,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surfaceRaised,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(BcRadius.xl)),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.textPrimary,
      inactiveTrackColor: p.border,
      thumbColor: p.textPrimary,
      overlayShape: SliderComponentShape.noOverlay,
    ),
    chipTheme: ChipThemeData(
      // 고른 칩 = 먹색 바탕 + 흰 글자, 안 고른 칩 = 얇은 선 (ADR 0074). 체크 표시는 없다.
      backgroundColor: p.canvas,
      selectedColor: p.textPrimary,
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.selected) ? BorderSide.none : BorderSide(color: p.border),
      ),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: BcSpace.xs, vertical: BcSpace.sm),
      labelStyle: text.labelMedium?.copyWith(
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.canvas : p.textPrimary,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.pill)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      // 알림 = 먹색 알약 (어두운 화면은 흰 알약).
      backgroundColor: p.textPrimary,
      contentTextStyle: text.bodyLarge?.copyWith(color: p.canvas),
      actionTextColor: p.canvas,
      shape: const StadiumBorder(),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.textPrimary : p.border,
      ),
      thumbColor: WidgetStatePropertyAll(p.canvas),
      trackOutlineColor: const WidgetStatePropertyAll(Color(0x00000000)),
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
