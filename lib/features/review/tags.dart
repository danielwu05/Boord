import 'package:flutter/widgets.dart';

import '../../data/models.dart';
import '../../data/repo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// The colour of a tag in the current style.
Color tagColor(BuildContext context, Tag tag) {
  final tokens = BorrdTheme.of(context);
  final colors = [tokens.accent, tokens.ink, tokens.mute, tokens.accent2];
  return colors[tag.colorIndex % colors.length];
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
          ChipLabel(tag.name, dotColor: tagColor(context, tag)),
      ],
    );
  }
}
