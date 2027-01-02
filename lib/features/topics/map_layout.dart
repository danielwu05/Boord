import 'dart:math';

import '../../data/models.dart';

/// Where the topics that build on each other stand: in rows, so that each one
/// is below everything it builds on.
class MapLayout {
  const MapLayout._(this.rows, this.links, this.alone);

  factory MapLayout.of(List<Topic> topics) {
    final ids = {for (final topic in topics) topic.id};
    final above = {
      for (final topic in topics)
        topic.id: {
          for (final id in topic.buildsOn)
            if (id != topic.id && ids.contains(id)) id,
        },
    };
    final below = <String, Set<String>>{};
    above.forEach((id, bases) {
      for (final base in bases) {
        (below[base] ??= {}).add(id);
      }
    });

    final row = <String, int>{};
    final open = <String>{};
    int rowOf(String id) {
      if (row[id] case final known?) return known;
      // Two devices can make a loop together. It is cut where it closes.
      if (!open.add(id)) return -1;
      var place = 0;
      for (final base in above[id]!) {
        place = max(place, rowOf(base) + 1);
      }
      open.remove(id);
      return row[id] = place;
    }

    final rows = <List<String>>[];
    final alone = <String>[];
    for (final topic in topics) {
      final id = topic.id;
      if (above[id]!.isEmpty && !below.containsKey(id)) {
        alone.add(id);
        continue;
      }
      final place = rowOf(id);
      while (rows.length <= place) {
        rows.add([]);
      }
      rows[place].add(id);
    }
    _untangle(rows, above, below);
    return MapLayout._(rows, [
      for (final MapEntry(key: id, value: bases) in above.entries)
        for (final base in bases) (base: base, topic: id),
    ], alone);
  }

  /// Ids of the linked topics, from those that build on nothing downwards.
  final List<List<String>> rows;

  /// From a topic to one that builds on it.
  final List<({String base, String topic})> links;

  /// The topics without links, in the order they came.
  final List<String> alone;

  int get widest => rows.fold(0, (most, row) => max(most, row.length));

  /// Moves each topic near those it is linked to, so that fewer lines cross.
  static void _untangle(
    List<List<String>> rows,
    Map<String, Set<String>> above,
    Map<String, Set<String>> below,
  ) {
    final place = <String, double>{};
    void note(List<String> row) {
      for (final (i, id) in row.indexed) {
        place[id] = i - (row.length - 1) / 2;
      }
    }

    rows.forEach(note);
    for (var round = 0; round < 6; round++) {
      final down = round.isEven;
      for (final row in down ? rows : rows.reversed) {
        final near = down ? above : below;
        final wanted = {
          for (final id in row)
            id: switch (near[id]) {
              final ids? when ids.isNotEmpty =>
                ids.fold(0.0, (sum, other) => sum + place[other]!) / ids.length,
              _ => place[id]!,
            },
        };
        row.sort((a, b) {
          final order = wanted[a]!.compareTo(wanted[b]!);
          return order != 0 ? order : place[a]!.compareTo(place[b]!);
        });
        note(row);
      }
    }
  }
}
