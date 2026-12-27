import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../ui/ui.dart';

/// The colours a tag can have, with their names. All are easy to see on light
/// and dark cards. Tags store the position, so only add colours at the end.
const tagColors = [
  (Color(0xff2f7de1), 'Blue'),
  (Color(0xffd9660b), 'Orange'),
  (Color(0xff2e9447), 'Green'),
  (Color(0xffd6409f), 'Pink'),
  (Color(0xff8e5ce0), 'Purple'),
  (Color(0xff12918a), 'Teal'),
  (Color(0xffdc3d43), 'Red'),
  (Color(0xffa87d00), 'Gold'),
  (Color(0xff9a6a45), 'Brown'),
  (Color(0xff7a7d85), 'Grey'),
];

Color colorAt(int index) => tagColors[index % tagColors.length].$1;

Color tagColor(Tag tag) => colorAt(tag.colorIndex);

/// The colour the user gave to a category of the calendar.
Color watchCategoryColor(WidgetRef ref, Category category) =>
    colorAt(ref.watch(settingsProvider.select((s) => s.colorOf(category))));

String tagColorName(int index) => tagColors[index % tagColors.length].$2;

/// The colour for one more tag: the first of those that [tags] use least.
int nextTagColor(List<Tag> tags) {
  final uses = List.filled(tagColors.length, 0);
  for (final tag in tags) {
    uses[tag.colorIndex % tagColors.length]++;
  }
  return uses.indexOf(uses.reduce(min));
}

/// The tags with [ids] as small labels, up to [most].
class TagChips extends StatelessWidget {
  const TagChips({super.key, required this.ids, required this.tags, this.most});

  final Iterable<String> ids;
  final List<Tag> tags;
  final int? most;

  @override
  Widget build(BuildContext context) {
    final found = ids.map(tags.byId).nonNulls.toList();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final tag in found.take(most ?? found.length))
          ChipLabel(tag.name, dotColor: tagColor(tag)),
      ],
    );
  }
}

/// The colours of the tags with [ids], for places without room for names.
class TagDots extends StatelessWidget {
  const TagDots({super.key, required this.ids, required this.tags});

  final Iterable<String> ids;
  final List<Tag> tags;

  @override
  Widget build(BuildContext context) {
    final found = ids.map(tags.byId).nonNulls.toList();
    return Semantics(
      label: 'Tags: ${found.map((tag) => tag.name).join(', ')}',
      child: Wrap(
        spacing: 3,
        runSpacing: 3,
        children: [for (final tag in found) Dot(color: tagColor(tag), size: 8)],
      ),
    );
  }
}
