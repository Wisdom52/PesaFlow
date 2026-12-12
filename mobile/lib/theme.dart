import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Colours and shared building blocks, so every screen looks the same.
class Brand {
  static const deep = Color(0xFF053B2C);
  static const green = Color(0xFF0E6B4B);
  static const lime = Color(0xFFA5F44B);
  static const mint = Color(0xFFE5F5ED);
  static const ink = Color(0xFF101623);
  static const muted = Color(0xFF647081);
  static const line = Color(0xFFE4E8EC);
  static const field = Color(0xFFF5F7F8);
  static const track = Color(0xFFC6CACF);
  static const danger = Color(0xFFB3261E);

  static const gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [green, deep],
  );
}

final money = NumberFormat.currency(symbol: 'KSh ', decimalDigits: 2);

ThemeData buildTheme() {
  const buttonPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 15);
  const buttonText = TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15);
  OutlineInputBorder fieldBorder(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: color, width: width),
      );

  // Material's default letter spacing is made for Roboto and looks loose in Inter
  const snug = TextStyle(letterSpacing: 0);

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    textTheme: const TextTheme(
      titleMedium: snug,
      titleSmall: snug,
      bodyLarge: snug,
      bodyMedium: snug,
      bodySmall: snug,
      labelLarge: snug,
      labelMedium: snug,
      labelSmall: snug,
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: Brand.green,
      primary: Brand.green,
      onPrimary: Colors.white,
      secondary: Brand.lime,
      onSecondary: Brand.ink,
      surface: Colors.white,
      onSurface: Brand.ink,
      onSurfaceVariant: Brand.muted,
      error: Brand.danger,
    ),
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Brand.ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleSpacing: 20,
      titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 22, fontWeight: FontWeight.w700, color: Brand.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.lime,
        foregroundColor: Brand.ink,
        padding: buttonPadding,
        textStyle: buttonText,
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.ink,
        side: const BorderSide(color: Brand.line),
        padding: buttonPadding,
        textStyle: buttonText,
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Brand.green, textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: fieldBorder(Brand.line),
      enabledBorder: fieldBorder(Brand.line),
      focusedBorder: fieldBorder(Brand.green, 1.5),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Brand.green),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Brand.ink,
      actionTextColor: Brand.lime,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
  );
}

/// White card with a thin outline
class BrandCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const BrandCard({super.key, required this.child, this.padding = const EdgeInsets.all(20)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Brand.line),
        boxShadow: const [BoxShadow(color: Color(0x0A101623), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: child,
    );
  }
}

class MintIcon extends StatelessWidget {
  final IconData icon;
  final double size;

  const MintIcon(this.icon, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Brand.mint, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.46, color: Brand.deep),
    );
  }
}

/// Round outlined button. Use [onDark] on the green header.
class RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool onDark;

  const RoundButton({super.key, required this.icon, required this.tooltip, this.onPressed, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 20),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(48),
        foregroundColor: onDark ? Colors.white : Brand.ink,
        backgroundColor: onDark ? const Color(0x1FFFFFFF) : Colors.white,
        side: BorderSide(color: onDark ? const Color(0x33FFFFFF) : Brand.line),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;

  const Pill(this.text, {super.key, this.background = Brand.ink, this.foreground = Colors.white});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(color: background, shape: const StadiumBorder()),
      child: Text(text, style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// A label above an amount. Long amounts shrink to fit instead of being cut off.
class Figure extends StatelessWidget {
  final String label;
  final String value;

  /// Matches the label to a part of a [SplitBar]
  final Color? dot;

  const Figure({super.key, required this.label, required this.value, this.dot});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (dot != null) ...[
              Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Brand.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// Shows how money in (lime) compares with money out (grey)
class SplitBar extends StatelessWidget {
  final double moneyIn;
  final double moneyOut;

  const SplitBar({super.key, required this.moneyIn, required this.moneyOut});

  @override
  Widget build(BuildContext context) {
    Widget part(double value, Color color) => Expanded(
          flex: (value / (moneyIn + moneyOut) * 1000).round().clamp(20, 1000),
          child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5))),
        );

    return ExcludeSemantics(
      child: SizedBox(
        height: 10,
        child: Row(
          spacing: 4,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (moneyIn > 0) part(moneyIn, Brand.lime),
            if (moneyOut > 0) part(moneyOut, Brand.track),
            if (moneyIn <= 0 && moneyOut <= 0)
              const Expanded(child: DecoratedBox(decoration: BoxDecoration(color: Brand.line))),
          ],
        ),
      ),
    );
  }
}

/// Every category the parser assigns, with its icon and a label short enough for the dashboard
const categories = <String, (String, IconData)>{
  'Income': ('Income', Icons.south_west_rounded),
  'Transfer': ('Transfers', Icons.north_east_rounded),
  'Bills & Utilities': ('Bills', Icons.receipt_long_outlined),
  'Shopping': ('Shopping', Icons.shopping_bag_outlined),
  'Cash Withdrawal': ('Cash', Icons.payments_outlined),
  'Airtime & Data': ('Airtime', Icons.phone_android_rounded),
  'Banking': ('Banking', Icons.account_balance_outlined),
  'General': ('Other', Icons.grid_view_rounded),
};

IconData categoryIcon(String category) => categories[category]?.$2 ?? Icons.grid_view_rounded;
