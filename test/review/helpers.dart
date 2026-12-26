import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';

var _n = 0;

Review review(
  String itemId,
  int grade,
  DateTime at, {
  ItemKind kind = ItemKind.card,
  ReviewMethod? method,
  String? id,
}) => Review(
  id: id ?? 'r${_n++}',
  itemId: itemId,
  kind: kind,
  grade: grade,
  at: at,
  method:
      method ?? (kind == ItemKind.card ? ReviewMethod.card : ReviewMethod.rate),
);

/// Every day of a year with midnight clock changes in São Paulo (2018) and of
/// this one.
Iterable<Day> everyDay() sync* {
  for (final year in [2018, 2026]) {
    for (var d = Day(year, 1, 1); d.year == year; d = d.addDays(1)) {
      yield d;
    }
  }
}
