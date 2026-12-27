import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'confirm.dart';
import 'new_tag.dart';
import 'problem.dart';
import 'tags.dart';
import 'try_write.dart';
import 'unsaved.dart';

/// Opens [editTags]. Nothing while there are no tags.
class EditTagsPill extends ConsumerWidget {
  const EditTagsPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(tagsProvider.select((tags) => tags.isEmpty))
      ? const SizedBox.shrink()
      : TagPill('Edit tags', dashed: true, onTap: () => editTags(context));
}

/// Renames and deletes tags. New names are stored when the dialog closes.
Future<void> editTags(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final names = <String, String>{};
  // What can be stored of them.
  List<Tag> renamed() {
    final tags = container.read(tagsProvider);
    return [
      for (final tag in tags)
        if (names[tag.id]?.trim() case final name?
            when name != tag.name && _problem(tags, names, tag) == null)
          tag.copyWith(name: name),
    ];
  }

  final done = watchUnsaved(context, () => renamed().isNotEmpty);
  await showBorrdDialog<void>(
    context,
    title: 'Edit tags',
    builder: (_) => _EditTags(names),
  );
  done();
  final changed = renamed();
  if (changed.isEmpty || !context.mounted) return;
  tryWrite(context, () {
    final repos = container.read(reposProvider);
    final before = container.read(tagsProvider);
    repos.commit(
      changed.length == 1
          ? 'Renamed the tag "${changed.single.name}"'
          : 'Renamed ${changed.length} tags',
      (batch) {
        for (final tag in changed) {
          batch.save(tag, base: before.byId(tag.id));
        }
      },
    );
  });
}

/// Why the name typed for [tag] cannot be stored, or null.
String? _problem(List<Tag> tags, Map<String, String> names, Tag tag) {
  final name = (names[tag.id] ?? tag.name).trim();
  if (name == tag.name) return null;
  if (name.isEmpty) return 'A tag needs a name.';
  if (name.length > longestTag) {
    return 'A tag can have up to $longestTag letters.';
  }
  final taken = tags.any(
    (other) =>
        other.id != tag.id &&
        (names[other.id] ?? other.name).trim().toLowerCase() ==
            name.toLowerCase(),
  );
  return taken ? 'There is already a tag "$name".' : null;
}

class _EditTags extends ConsumerStatefulWidget {
  const _EditTags(this.names);

  /// What is typed, by the id of the tag.
  final Map<String, String> names;

  @override
  ConsumerState<_EditTags> createState() => _EditTagsState();
}

class _EditTagsState extends ConsumerState<_EditTags> {
  Future<void> _delete(Tag tag) async {
    final events = ref
        .read(calEventsProvider)
        .where((event) => event.tags.contains(tag.id))
        .length;
    final cards = ref
        .read(flashcardsProvider)
        .where((card) => card.tags.contains(tag.id))
        .length;
    String count(int n, String what) => '${full(n)} $what${n == 1 ? '' : 's'}';
    final used = [
      if (events > 0) count(events, 'event'),
      if (cards > 0) count(cards, 'card'),
    ].join(' and ');
    final sure = await confirm(
      context,
      title: 'Delete the tag "${tag.name}"?',
      text: used.isEmpty
          ? 'Nothing uses it.'
          : '$used ${events + cards == 1 ? 'has' : 'have'} this tag. Only the '
                'tag goes away.',
      action: 'Delete',
    );
    if (!sure || !mounted) return;
    tryWrite(
      context,
      () => ref
          .read(tagRepoProvider)
          .delete(tag.id, message: 'Deleted the tag "${tag.name}"'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(tagsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text(
          'Events and flashcards share these tags.',
          style: body(context, size: 14.4, color: BorrdTheme.of(context).mute),
        ),
        if (tags.isEmpty) const Empty('No tags.'),
        for (final tag in tags)
          Column(
            key: ValueKey(tag.id),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                spacing: 10,
                children: [
                  Dot(color: tagColor(context, tag), size: 10),
                  Expanded(
                    child: Semantics(
                      label: 'Name of the tag ${tag.name}',
                      child: TextInput(
                        initialValue: tag.name,
                        onChanged: (text) =>
                            setState(() => widget.names[tag.id] = text),
                      ),
                    ),
                  ),
                  IconBtn(
                    Icons.delete_outline,
                    label: 'Delete the tag ${tag.name}',
                    onPressed: () => _delete(tag),
                  ),
                ],
              ),
              if (_problem(tags, widget.names, tag) case final problem?)
                Problem(problem),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Done',
            primary: true,
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ],
    );
  }
}
