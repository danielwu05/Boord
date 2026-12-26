import 'package:intl/intl.dart';

final _grouped = NumberFormat.decimalPattern('en');

/// Every digit: `12,840`.
String full(int n) => _grouped.format(n);

/// Short enough for a tile: `9,999`, `12.8k`, `1.2M`.
String fmt(int n) {
  final size = n.abs();
  if (size < 10000) return full(n);
  // From 999,500 on, thousands would round up to "1000k".
  if (size < 999500) return '${_short(n / 1000, size < 100000 ? 1 : 0)}k';
  return '${_short(n / 1000000, 1)}M';
}

/// For badges, which have room for three digits: `999+`.
String cap(int n) => n > 999 ? '999+' : '$n';

String _short(double n, int decimals) {
  final text = n.toStringAsFixed(decimals);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}
