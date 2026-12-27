import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../../shell/edit_tags.dart';
import '../../shell/tags.dart';
import 'decks.dart';
import '../../shell/new_tag.dart';

/// The tags, which filter the decks.
class TagsBlock extends ConsumerWidget {
  const TagsBlock({super.key, required this.selected, required this.onSelect});

  /// A tag id, or null for all decks.
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(tagCountsProvider);
    return Block(
      title: 'Tags',
      trailing: selected == null
          ? null
          : Btn('Clear filter', small: true, onPressed: () => onSelect(null)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final tag in ref.watch(tagsProvider))
                TagPill(
                  tag.name,
                  dotColor: tagColor(context, tag),
                  count: counts[tag.id] ?? 0,
                  selected: tag.id == selected,
                  onTap: () => onSelect(tag.id == selected ? null : tag.id),
                ),
              const NewTag(),
              const EditTagsPill(),
            ],
          ),
          Text(
            'Tap a tag to show and review only its cards. Add tags to a card '
            'in its editor.',
            style: body(
              context,
              size: 13.6,
              color: BorrdTheme.of(context).mute,
            ),
          ),
        ],
      ),
    );
  }
}
