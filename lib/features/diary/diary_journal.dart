import 'dart:convert';

import '../../core/day.dart';
import '../../data/store.dart';

/// A text that is not committed yet. [base] is what it was typed over, so that a
/// conflict is still noticed after a restart.
typedef JournalText = ({String base, String text});

/// The uncommitted diary texts, kept as one value of this device.
class DiaryJournal {
  DiaryJournal(this._store);

  static const key = 'diary_drafts';

  final Store _store;

  /// What is stored now, so that nothing is written twice.
  String? _stored;

  Map<Day, JournalText> read() {
    _stored = _store.deviceValue(key);
    final Object? json;
    try {
      json = jsonDecode(_stored ?? '{}');
    } on FormatException {
      return {};
    }
    final texts = <Day, JournalText>{};
    if (json is! Map<String, Object?>) return texts;
    for (final MapEntry(:key, :value) in json.entries) {
      if (value case {'base': final String base, 'text': final String text}) {
        try {
          texts[Day.parse(key)] = (base: base, text: text);
        } on FormatException {
          continue;
        }
      }
    }
    return texts;
  }

  /// Replaces everything. False when it could not be written.
  bool write(Map<Day, JournalText> texts) {
    final json = texts.isEmpty
        ? null
        : jsonEncode({
            for (final MapEntry(key: day, :value) in texts.entries)
              day.key: {'base': value.base, 'text': value.text},
          });
    if (json == _stored) return true;
    try {
      _store.setDeviceValue(key, json);
    } catch (_) {
      return false;
    }
    _stored = json;
    return true;
  }
}
