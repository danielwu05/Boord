import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../core/hlc.dart';

/// The field that marks a record as deleted. Names that start with `_` belong
/// to the store.
const deletedField = '_deleted';

/// One field of one record given a new value.
class Op {
  const Op({
    required this.type,
    required this.id,
    required this.field,
    required this.value,
    this.base = const [],
  }) : removed = false;

  /// Takes the field away, which is not the same as setting it to null.
  const Op.remove({
    required this.type,
    required this.id,
    required this.field,
    this.base = const [],
  }) : value = null,
       removed = true;

  final String type;
  final String id;
  final String field;

  /// Any JSON value.
  final Object? value;
  final bool removed;

  /// The clocks of the versions of this field that this one replaces, sorted.
  final List<Hlc> base;

  Map<String, Object?> toJson() => {
    'type': type,
    'id': id,
    'field': field,
    if (!removed) 'value': value,
    'base': [for (final hlc in base) hlc.toString()],
  };
}

/// A set of changes written together. Commits never change once written.
class Commit {
  /// Trusts [id]; call [validate] on commits from elsewhere.
  Commit({
    required this.id,
    required List<String> parents,
    required this.device,
    required this.hlc,
    required this.message,
    required List<Op> ops,
  }) : parents = List.unmodifiable(parents),
       ops = List.unmodifiable(ops);

  /// Builds a commit and computes its id.
  factory Commit.create({
    required List<String> parents,
    required String device,
    required Hlc hlc,
    required String message,
    required List<Op> ops,
  }) {
    final content = _content(parents, device, hlc, message, ops);
    return Commit(
      id: _hash(content),
      parents: parents,
      device: device,
      hlc: hlc,
      message: message,
      ops: ops,
    );
  }

  /// Reads [toJson] output. Throws [FormatException] when the shape is wrong.
  /// Does not check the rules: call [validate].
  factory Commit.fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'parents': final List<Object?> parents,
      'device': final String device,
      'hlc': final String hlc,
      'message': final String message,
      'ops': final List<Object?> ops,
    }) {
      return Commit(
        id: id,
        parents: _strings(parents),
        device: device,
        hlc: Hlc.parse(hlc),
        message: message,
        ops: [for (final op in ops) _op(op)],
      );
    }
    throw const FormatException('Not a commit');
  }

  /// SHA-256 of the canonical JSON of everything else in the commit.
  final String id;

  /// The newest commits this one was made on top of.
  final List<String> parents;
  final String device;
  final Hlc hlc;
  final String message;
  final List<Op> ops;

  Map<String, Object?> toJson() => {
    'id': id,
    ..._content(parents, device, hlc, message, ops),
  };

  /// Throws [FormatException] unless the id matches the content and the
  /// operations follow the rules that merging relies on.
  void validate() {
    final String actual;
    try {
      actual = _hash(_content(parents, device, hlc, message, ops));
    } on ArgumentError catch (e) {
      throw FormatException('Commit $id holds a value that is not JSON: $e');
    }
    if (actual != id) {
      throw FormatException('Commit $id does not match its content');
    }
    if (hlc.device != device) {
      throw FormatException('Commit $id has the clock of another device');
    }
    if (hlc.millis > _latestMillis) {
      throw FormatException('Commit $id has an impossible date');
    }
    final seen = <(String, String, String)>{};
    for (final op in ops) {
      if (!isValidName(op.type) ||
          !isValidName(op.id) ||
          !isValidName(op.field) ||
          (op.field.startsWith('_') &&
              (op.field != deletedField || op.value is! bool))) {
        throw FormatException('Commit $id has a malformed operation');
      }
      if (!seen.add((op.type, op.id, op.field))) {
        throw FormatException('Commit $id writes a field twice');
      }
      if (op.base.any((replaced) => replaced.compareTo(hlc) >= 0)) {
        throw FormatException('Commit $id replaces a later version');
      }
    }
  }

  /// The end of the year 9999. Local clocks move past every clock they see, so
  /// one near [Hlc.maxMillis] would leave no room for later writes.
  static const _latestMillis = 253402300799999;

  static Map<String, Object?> _content(
    List<String> parents,
    String device,
    Hlc hlc,
    String message,
    List<Op> ops,
  ) => {
    'parents': parents,
    'device': device,
    'hlc': hlc.toString(),
    'message': message,
    'ops': [for (final op in ops) op.toJson()],
  };

  static String _hash(Map<String, Object?> content) =>
      sha256.convert(utf8.encode(canonicalJson(content))).toString();

  static Op _op(Object? json) {
    if (json case {
      'type': final String type,
      'id': final String id,
      'field': final String field,
      'base': final List<Object?> base,
    }) {
      final clocks = [for (final hlc in _strings(base)) Hlc.parse(hlc)];
      return json.containsKey('value')
          ? Op(
              type: type,
              id: id,
              field: field,
              value: json['value'],
              base: clocks,
            )
          : Op.remove(type: type, id: id, field: field, base: clocks);
    }
    throw const FormatException('Not an operation');
  }

  static List<String> _strings(List<Object?> json) => [
    for (final item in json)
      item is String ? item : throw const FormatException('Not a commit'),
  ];
}

/// Whether [name] can be a type, record id or field: not empty, and unchanged
/// by a trip through UTF-8.
bool isValidName(String name) =>
    name.isNotEmpty && utf8.decode(utf8.encode(name)) == name;

/// JSON text with sorted keys, so equal content gives equal text. Throws
/// [ArgumentError] when [value] is not JSON.
String canonicalJson(Object? value) => jsonEncode(_canonical(value));

Object? _canonical(Object? value) => switch (value) {
  null || bool() || int() || String() => value,
  double() when value.isFinite => value,
  List() => [for (final item in value) _canonical(item)],
  Map() when value.keys.every((key) => key is String) => {
    for (final key in value.keys.cast<String>().toList()..sort())
      key: _canonical(value[key]),
  },
  _ => throw ArgumentError.value(value, 'value', 'Not a JSON value'),
};

/// Whether two JSON values are equal. Key order does not matter, and 1 equals
/// 1.0.
bool jsonEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && jsonEquals(a[key], b[key]));
  }
  return a == b;
}
