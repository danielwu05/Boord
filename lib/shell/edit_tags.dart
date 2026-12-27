import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../data/settings.dart';
import '../theme/borrd_theme.dart';
import '../ui/ui.dart';
import 'colour_button.dart';
import 'confirm.dart';
import 'new_tag.dart';
import 'problem.dart';
import 'tags.dart';
import 'try_write.dart';
import 'unsaved.dart';

/// Opens [editTags]. Nothing while there is nothing to edit.
class EditTagsPill extends ConsumerWidget {
  const EditTagsPill({super.key, this.categories = const {}});

  /// The calendar's categories, whose colours can be changed too, with names.
  final Map<Category, String> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      categories.isEmpty &&
          ref.watch(tagsProvider.select((tags) => tags.isEmpty))
      ? const SizedBox.shrink()
      : TagPill(
          'Edit tags',
          dashed: true,
          onTap: () => editTags(context, categories),
        );
}

/// Renames, colours and deletes tags. New names are stored when the dialog closes.
Future<void> editTags(
  BuildContext context, [
  Map<Category, String> categories = const {},
]) async {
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
    builder: (_) => _EditTags(names, categories),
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
  const _EditTags(this.names, this.categories);

  /// What is typed, by the id of the tag.
  final Map<String, String> names;
  final Map<Category, String> categories;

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

  void _colour(Tag tag, int color) => tryWrite(
    context,
    () => ref
        .read(tagRepoProvider)
        .save(
          tag.copyWith(colorIndex: color),
          base: tag,
          message:
              'Changed the colour of the tag "${tag.name}" to '
              '${tagColorName(color).toLowerCase()}',
        ),
  );

  void _colourCategory(Category category, String name, int color) =>
      tryWrite(context, () {
        final repo = ref.read(settingsRepoProvider);
        final now = repo.get(Settings.recordId) ?? const Settings();
        repo.save(
          now.withColor(category, color),
          base: now,
          message:
              'Changed the colour of $name to '
              '${tagColorName(color).toLowerCase()}',
        );
      });

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(tagsProvider);
    final settings = ref.watch(settingsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final MapEntry(key: category, value: name)
            in widget.categories.entries)
          Row(
            spacing: 10,
            children: [
              ColourButton(
                index: settings.colorOf(category),
                what: name,
                onPicked: (color) => _colourCategory(category, name, color),
              ),
              Expanded(child: Text(name, style: body(context))),
            ],
          ),
        if (tags.isEmpty && widget.categories.isEmpty) const Empty('No tags.'),
        for (final tag in tags)
          Column(
            key: ValueKey(tag.id),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                spacing: 10,
                children: [
                  ColourButton(
                    index: tag.colorIndex,
                    what: 'the tag ${tag.name}',
                    onPicked: (color) => _colour(tag, color),
                  ),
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
