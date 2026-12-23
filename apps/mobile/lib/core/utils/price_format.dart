/// "1,250,000.00": every price in the app shows its two decimals, also when they are zero.
String formatPrice(double v) {
  final fixed = v.abs().toStringAsFixed(2);
  final dot = fixed.length - 3;
  final whole = fixed.substring(0, dot).replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  // -0.001 is shown as 0.00, not as -0.00.
  final minus = v < 0 && double.parse(fixed) != 0 ? '-' : '';
  return '$minus$whole${fixed.substring(dot)}';
}
