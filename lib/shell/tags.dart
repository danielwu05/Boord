import 'dart:math';

import 'package:flutter/widgets.dart';

import '../data/models.dart';
import '../data/repo.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';

Color tagColor(Tag tag) => Color(0xff000000 | tag.color);

/// [color] the way a [Tag] has it.
int rgbOf(Color color) => color.toARGB32() & 0xffffff;

/// What something with the tags [ids] is drawn in: the colour of its first tag.
/// Without a tag it has none of its own.
Color colorOfTags(BuildContext context, Iterable<String> ids, List<Tag> tags) =>
    switch (ids.map(tags.byId).nonNulls.firstOrNull) {
      final tag? => tagColor(tag),
      null => BorrdTheme.of(context).mute,
    };

/// A colour to start one more tag with: the first of those that [tags] use
/// least.
int nextTagColor(List<Tag> tags) {
  const all = Tag.firstTagColors;
  int uses(int color) => tags.where((tag) => tag.color == color).length;
  final least = all.map(uses).reduce(min);
  return all.firstWhere((color) => uses(color) == least);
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

/// The colours of the tags with [ids] after the first, whose colour the whole
/// item has, for places without room for names.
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
        children: [
          for (final tag in found.skip(1)) Dot(color: tagColor(tag), size: 8),
        ],
      ),
    );
  }
}
