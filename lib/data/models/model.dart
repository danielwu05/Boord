import '../../core/day.dart';

/// An immutable view of one stored record.
///
/// Every subclass has a static `typeName` and a `fromRecord` constructor that
/// never throws: a missing, damaged or unknown field gets a default, because
/// records can come from newer versions of borrd. Instants read from records
/// are in UTC; use `toLocal` or [Day.of] before showing them.
abstract class Model {
  const Model();

  /// The record type, for example `task`.
  String get type;

  /// For models whose id follows from their content, a record read with a
  /// damaged id keeps that id, so that saving it cannot overwrite another one.
  String get id;

  /// All fields as JSON values. Days are `yyyy-MM-dd`, instants UTC ISO 8601.
  Map<String, Object?> toFields();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Model &&
          other.type == type &&
          other.id == id &&
          sameJson(other.toFields(), toFields());

  @override
  int get hashCode => Object.hash(type, id);

  @override
  String toString() => '$type $id ${toFields()}';
}

/// The default of `copyWith` parameters that may be set to null.
const Object keep = _Keep();

class _Keep {
  const _Keep();
}

/// [current] when [value] is [keep], otherwise [value], which may be null.
T orKeep<T>(Object? value, T current) =>
    identical(value, keep) ? current : value as T;

/// Whether two JSON values are equal, looking inside lists and maps.
bool sameJson(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameJson(a[k], b[k]));
  }
  return a == b;
}

// Tolerant readers for field values.

String readText(Object? value) => value is String ? value : '';

String? readTextOrNull(Object? value) => value is String ? value : null;

/// A whole number from [min] to [max], or null when [value] is not a number.
int? readIntOrNull(Object? value, {int min = 0, int max = 1 << 31}) =>
    value is num && value.isFinite ? value.clamp(min, max).round() : null;

int readInt(Object? value, {int or = 0, int min = 0, int max = 1 << 31}) =>
    readIntOrNull(value, min: min, max: max) ?? or;

// Dates far outside a lifetime are damage, and extreme ones make date
// arithmetic throw.
bool _isPlausible(int year) => year >= 1900 && year <= 2200;

DateTime? readInstantOrNull(Object? value) {
  final time = value is String ? DateTime.tryParse(value)?.toUtc() : null;
  return time != null && _isPlausible(time.year) ? time : null;
}

/// The start of 1970 stands for an unknown instant.
DateTime readInstant(Object? value) =>
    readInstantOrNull(value) ?? DateTime.utc(1970);

String writeInstant(DateTime value) => value.toUtc().toIso8601String();

Day? readDayOrNull(Object? value) {
  if (value is! String) return null;
  try {
    final day = Day.parse(value);
    return _isPlausible(day.year) ? day : null;
  } on FormatException {
    return null;
  }
}

T readEnum<T extends Enum>(List<T> values, Object? value, T or) {
  for (final v in values) {
    if (v.name == value) return v;
  }
  return or;
}

List<String> readTexts(Object? value) =>
    value is List ? List.unmodifiable(value.whereType<String>()) : const [];
