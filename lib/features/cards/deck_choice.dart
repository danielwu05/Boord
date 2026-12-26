import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// The decks left out of the review, by id. The choice is for one day and
/// device, and is still there when the app was closed during the review.
final deckChoiceProvider = NotifierProvider<DeckChoice, Set<String>>(
  DeckChoice.new,
);

class DeckChoice extends Notifier<Set<String>> {
  static const _key = 'cards.decksLeftOut';

  @override
  Set<String> build() {
    final today = ref.watch(todayProvider);
    final stored = ref.watch(storeProvider).deviceValue(_key);
    if (stored == null) return const {};
    try {
      final value = jsonDecode(stored);
      if (value case {'day': final String day, 'decks': final List decks}
          when day == today.key) {
        return decks.whereType<String>().toSet();
      }
    } on FormatException {
      // Damaged. The next choice replaces it.
    }
    return const {};
  }

  void leaveOut(Set<String> decks) {
    state = decks;
    ref
        .read(storeProvider)
        .setDeviceValue(
          _key,
          decks.isEmpty
              ? null
              : jsonEncode({
                  'day': ref.read(todayProvider).key,
                  'decks': decks.toList(),
                }),
        );
  }
}
