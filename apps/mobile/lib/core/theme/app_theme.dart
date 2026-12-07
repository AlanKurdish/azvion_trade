import 'package:flutter/material.dart';

/// "Gold & Graphite" design tokens, from the AZNE Claude Design canvas.
/// Read them in widgets with `context.colors`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.ground,
    required this.surface,
    required this.raised,
    required this.border,
    required this.text,
    required this.muted,
    required this.gold,
    required this.goldText,
    required this.goldSoft,
    required this.onGold,
    required this.silver,
    required this.buy,
    required this.sell,
    required this.warning,
  });

  /// Page background.
  final Color ground;

  /// Cards, sheets, the navigation bar.
  final Color surface;

  /// Inputs, chips and rows inside a card.
  final Color raised;
  final Color border;
  final Color text;
  final Color muted;

  /// Brand gold, for fills (buttons, balance card, selected chip).
  final Color gold;

  /// Gold for text and icons on the page background (darker in light mode
  /// so it stays readable).
  final Color goldText;

  /// Tinted gold background (icon tiles, selected nav pill).
  final Color goldSoft;

  /// Text on a gold fill.
  final Color onGold;
  final Color silver;
  final Color buy;
  final Color sell;
  final Color warning;

  Color get buySoft => buy.withValues(alpha: 0.12);
  Color get sellSoft => sell.withValues(alpha: 0.12);
  Color get warningSoft => warning.withValues(alpha: 0.14);
  Color get silverSoft => silver.withValues(alpha: 0.14);

  /// Green for gains, red for losses, muted for zero.
  Color pnl(num value) => value > 0 ? buy : (value < 0 ? sell : muted);

  static const dark = AppColors(
    ground: Color(0xFF0B0E14),
    surface: Color(0xFF131722),
    raised: Color(0xFF1A1F2B),
    border: Color(0xFF252B38),
    text: Color(0xFFF3F1EC),
    muted: Color(0xFF98A0AE),
    gold: Color(0xFFD4AF37),
    goldText: Color(0xFFD4AF37),
    goldSoft: Color(0x24D4AF37),
    onGold: Color(0xFF14161B),
    silver: Color(0xFFC9CDD4),
    buy: Color(0xFF34C38F),
    sell: Color(0xFFF2615D),
    warning: Color(0xFFF0A030),
  );

  static const light = AppColors(
    ground: Color(0xFFF5F3EE),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF0EDE6),
    border: Color(0xFFE5E0D5),
    text: Color(0xFF14161B),
    muted: Color(0xFF636A76),
    gold: Color(0xFFD4AF37),
    goldText: Color(0xFF8A6D17),
    goldSoft: Color(0x29D4AF37),
    onGold: Color(0xFF14161B),
    silver: Color(0xFF6E7480),
    buy: Color(0xFF0F7D52),
    sell: Color(0xFFC8342F),
    warning: Color(0xFFB86E00),
  );

  @override
  AppColors copyWith({
    Color? ground,
    Color? surface,
    Color? raised,
    Color? border,
    Color? text,
    Color? muted,
    Color? gold,
    Color? goldText,
    Color? goldSoft,
    Color? onGold,
    Color? silver,
    Color? buy,
    Color? sell,
    Color? warning,
  }) {
    return AppColors(
      ground: ground ?? this.ground,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      border: border ?? this.border,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      gold: gold ?? this.gold,
      goldText: goldText ?? this.goldText,
      goldSoft: goldSoft ?? this.goldSoft,
      onGold: onGold ?? this.onGold,
      silver: silver ?? this.silver,
      buy: buy ?? this.buy,
      sell: sell ?? this.sell,
      warning: warning ?? this.warning,
    );
  }

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      ground: l(ground, other.ground),
      surface: l(surface, other.surface),
      raised: l(raised, other.raised),
      border: l(border, other.border),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      gold: l(gold, other.gold),
      goldText: l(goldText, other.goldText),
      goldSoft: l(goldSoft, other.goldSoft),
      onGold: l(onGold, other.onGold),
      silver: l(silver, other.silver),
      buy: l(buy, other.buy),
      sell: l(sell, other.sell),
      warning: l(warning, other.warning),
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.dark;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

/// Corner radii and sizes shared by every screen.
class AppRadius {
  static const double card = 18;
  static const double hero = 22;
  static const double control = 14;
  static const double tile = 12;
  static const double pill = 999;
}

class AppTheme {
  // Kept for older call sites.
  static const Color primaryColor = Color(0xFFD4AF37);
  static const Color errorColor = Color(0xFFF2615D);
  static const Color successColor = Color(0xFF34C38F);

  /// RTL languages use the Rabar font.
  static const _rtlLocales = {'ar', 'ckb'};

  static ThemeData darkThemeFor(String languageCode) =>
      _build(AppColors.dark, Brightness.dark, _fontFor(languageCode));

  static ThemeData lightThemeFor(String languageCode) =>
      _build(AppColors.light, Brightness.light, _fontFor(languageCode));

  static ThemeData get darkTheme => _build(AppColors.dark, Brightness.dark, null);
  static ThemeData get lightTheme => _build(AppColors.light, Brightness.light, null);

  static String? _fontFor(String languageCode) =>
      _rtlLocales.contains(languageCode) ? 'Rabar' : null;

  static ThemeData _build(AppColors c, Brightness brightness, String? font) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.gold,
      onPrimary: c.onGold,
      primaryContainer: c.goldSoft,
      onPrimaryContainer: c.goldText,
      secondary: c.goldText,
      onSecondary: c.onGold,
      surface: c.surface,
      onSurface: c.text,
      onSurfaceVariant: c.muted,
      surfaceContainerLowest: c.ground,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.raised,
      surfaceContainerHighest: c.raised,
      outline: c.border,
      outlineVariant: c.border,
      error: c.sell,
      onError: Colors.white,
      tertiary: c.buy,
      onTertiary: Colors.white,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: font,
      colorScheme: scheme,
    );
    final text = base.textTheme.apply(bodyColor: c.text, displayColor: c.text, fontFamily: font);
    final controlShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control));
    const buttonSize = Size.fromHeight(52);
    final buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFamily: font);

    OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      extensions: [c],
      scaffoldBackgroundColor: c.ground,
      canvasColor: c.ground,
      dividerColor: c.border,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.4),
        titleLarge: text.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
        titleMedium: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        bodySmall: text.bodySmall?.copyWith(color: c.muted),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.ground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        iconTheme: IconThemeData(color: c.text),
        titleTextStyle: TextStyle(color: c.text, fontSize: 18, fontWeight: FontWeight.w600, fontFamily: font),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: c.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.gold,
          foregroundColor: c.onGold,
          disabledBackgroundColor: c.gold.withValues(alpha: 0.4),
          disabledForegroundColor: c.onGold.withValues(alpha: 0.6),
          elevation: 0,
          minimumSize: buttonSize,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: controlShape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.gold,
          foregroundColor: c.onGold,
          disabledBackgroundColor: c.gold.withValues(alpha: 0.4),
          disabledForegroundColor: c.onGold.withValues(alpha: 0.6),
          minimumSize: buttonSize,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: controlShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          minimumSize: buttonSize,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          side: BorderSide(color: c.border),
          shape: controlShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.goldText,
          minimumSize: const Size(48, 44),
          shape: controlShape,
          textStyle: buttonText.copyWith(fontSize: 14),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.text,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.tile)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.raised,
        hintStyle: TextStyle(color: c.muted.withValues(alpha: 0.8)),
        labelStyle: TextStyle(color: c.muted),
        floatingLabelStyle: TextStyle(color: c.goldText),
        prefixIconColor: c.muted,
        suffixIconColor: c.muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: field(c.border),
        enabledBorder: field(c.border),
        focusedBorder: field(c.gold, 1.5),
        errorBorder: field(c.sell),
        focusedErrorBorder: field(c.sell, 1.5),
        errorStyle: TextStyle(color: c.sell, fontSize: 12.5),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.raised,
        selectedColor: c.gold,
        disabledColor: c.raised,
        labelStyle: TextStyle(color: c.muted, fontWeight: FontWeight.w600, fontSize: 13, fontFamily: font),
        secondaryLabelStyle: TextStyle(color: c.onGold, fontWeight: FontWeight.w600, fontSize: 13, fontFamily: font),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        showCheckmark: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 72,
        indicatorColor: c.goldSoft,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? c.goldText : c.muted),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: 11.5,
            fontFamily: font,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? c.goldText : c.muted,
          ),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: c.surface,
        selectedItemColor: c.goldText,
        unselectedItemColor: c.muted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.text,
        unselectedLabelColor: c.muted,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        indicator: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(10)),
        labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, fontFamily: font),
        unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w500, fontSize: 14, fontFamily: font),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: c.raised,
          foregroundColor: c.muted,
          selectedBackgroundColor: c.gold,
          selectedForegroundColor: c.onGold,
          side: BorderSide(color: c.border),
          textStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, fontFamily: font),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.hero)),
        titleTextStyle: TextStyle(color: c.text, fontSize: 18, fontWeight: FontWeight.w700, fontFamily: font),
        contentTextStyle: TextStyle(color: c.muted, fontSize: 14.5, height: 1.45, fontFamily: font),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.border,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.hero)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: brightness == Brightness.dark ? c.raised : c.text,
        contentTextStyle: TextStyle(
          color: brightness == Brightness.dark ? c.text : c.surface,
          fontSize: 14,
          fontFamily: font,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.tile)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.muted,
        textColor: c.text,
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onGold : c.muted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.gold : c.raised),
        trackOutlineColor: WidgetStateProperty.all(c.border),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.gold, linearTrackColor: c.raised),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(color: c.border),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.gold,
        selectionColor: c.gold.withValues(alpha: 0.3),
        selectionHandleColor: c.gold,
      ),
    );
  }
}
