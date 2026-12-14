/// Formats a value for display, truncating toward zero to whole units.
/// Nonzero magnitudes below one display as `<1` or `>-1`.
String formatWhole(double value) => _format(value, 0, display: true);

/// Formats a value for display, truncating toward zero to two decimals.
/// Nonzero magnitudes below 0.01 display as `<0.01` or `>-0.01`.
String formatTwoDecimals(double value) => _format(value, 2, display: true);

/// Formats a legacy value for editing without a less-than marker.
String editableWhole(double value) => _format(value, 0, display: false);

/// Formats a legacy value for editing without a less-than marker.
String editableTwoDecimals(double value) => _format(value, 2, display: false);

/// Accepts nonempty nonnegative ASCII integer input only.
bool isWholeInput(String value) => _matchesEntirely(_wholeInput, value);

/// Accepts nonnegative finite decimals with at most two fractional digits.
/// A leading dot requires at least one digit; a trailing dot is allowed.
bool isTwoDecimalInput(String value) =>
    _matchesEntirely(_twoDecimalInput, value) &&
    (double.tryParse(value)?.isFinite ?? false);

final _wholeInput = RegExp(r'^[0-9]+$');
final _twoDecimalInput = RegExp(r'^(?:[0-9]+(?:\.[0-9]{0,2})?|\.[0-9]{1,2})$');

bool _matchesEntirely(RegExp pattern, String value) {
  final match = pattern.firstMatch(value);
  return match != null && match.end == value.length;
}

String _format(double value, int places, {required bool display}) {
  // Keep exceptional values recognizable; callers are responsible for validation.
  if (!value.isFinite) return value.toString();
  if (value == 0) return '0';
  if (display && value.abs() < (places == 0 ? 1 : 0.01)) {
    if (value.isNegative) return places == 0 ? '>-1' : '>-0.01';
    return places == 0 ? '<1' : '<0.01';
  }

  // Expand Dart's canonical decimal representation, including its exponent.
  // Never multiply the double: that can introduce a rounding boundary error.
  final source = value.abs().toString().toLowerCase().split('e');
  final mantissa = source[0];
  final exponent = source.length == 2 ? int.parse(source[1]) : 0;
  final dot = mantissa.indexOf('.');
  final decimalPosition = (dot == -1 ? mantissa.length : dot) + exponent;
  final digits = mantissa.replaceAll('.', '');
  final String expanded;
  final int point;
  if (decimalPosition <= 0) {
    expanded = '${'0' * (1 - decimalPosition)}$digits';
    point = 1;
  } else if (decimalPosition >= digits.length) {
    expanded = digits + '0' * (decimalPosition - digits.length);
    point = expanded.length;
  } else {
    expanded = digits;
    point = decimalPosition;
  }

  var whole = expanded.substring(0, point).replaceFirst(RegExp(r'^0+'), '');
  if (whole.isEmpty) whole = '0';
  final end = (point + places).clamp(point, expanded.length);
  final fraction = expanded
      .substring(point, end)
      .replaceFirst(RegExp(r'0+$'), '');
  final result = fraction.isEmpty ? whole : '$whole.$fraction';
  return value.isNegative && result != '0' ? '-$result' : result;
}
