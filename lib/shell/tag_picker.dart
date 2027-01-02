import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../ui/ui.dart';
import 'new_tag.dart';
import 'tags.dart';

/// The tags to choose from, with a way to add one. What is typed for a new tag
/// is the caller's to keep, and to add when it saves.
class TagPicker extends ConsumerWidget {
  const TagPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.text,
    required this.color,
    required this.onTyped,
    required this.onColor,
  });

  /// Ids of tags.
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;

  /// See [NewTag].
  final String text;
  final int? color;
  final ValueChanged<String> onTyped;
  final ValueChanged<int?> onColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final tag in ref.watch(tagsProvider))
        TagPill(
          tag.name,
          dotColor: tagColor(tag),
          selected: selected.contains(tag.id),
          onTap: () => onChanged(
            selected.contains(tag.id)
                ? [
                    for (final id in selected)
                      if (id != tag.id) id,
                  ]
                : [...selected, tag.id],
          ),
        ),
      NewTag(
        text: text,
        color: color,
        onTyped: onTyped,
        onColor: onColor,
        onAdded: (tag) {
          if (!selected.contains(tag.id)) onChanged([...selected, tag.id]);
        },
      ),
    ],
  );
}
