import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/repo.dart';
import '../ui/ui.dart';
import 'colour_button.dart';
import 'problem.dart';
import 'tags.dart';

/// How many letters the name of a tag can have.
const longestTag = 40;

/// The one of [tags] with this name, in capitals or not.
Tag? tagNamed(List<Tag> tags, String name) {
  for (final tag in tags) {
    if (tag.name.toLowerCase() == name.toLowerCase()) return tag;
  }
  return null;
}

/// The tag whose name was typed in a [NewTag] but not added, which saving adds
/// to [batch]: the one of [all] with this name, or a new one.
Tag typedTag(Batch batch, List<Tag> all, String name, int? color) =>
    tagNamed(all, name) ??
    batch.save(Tag(id: '', name: name, color: color ?? nextTagColor(all)));

/// "Tag" with a plus, which turns into a text box for the name of a new tag.
class NewTag extends ConsumerStatefulWidget {
  const NewTag({
    super.key,
    this.text = '',
    this.color,
    this.onTyped,
    this.onColor,
    this.onAdded,
  });

  /// A name that was typed before. The text box is open when there is one.
  final String text;

  /// The colour that was picked before, if any, as in [Tag.color].
  final int? color;

  /// Called with the colour picked for the tag, and null once it is added.
  final ValueChanged<int?>? onColor;

  /// Called with each change of the name that is not added yet.
  final ValueChanged<String>? onTyped;

  /// Also called with an existing tag when it has the typed name.
  final ValueChanged<Tag>? onAdded;

  @override
  ConsumerState<NewTag> createState() => _NewTagState();
}

class _NewTagState extends ConsumerState<NewTag> {
  late bool _open = widget.text.isNotEmpty;
  late final _name = TextEditingController(text: widget.text);
  late int? _color = widget.color;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _close() {
    setState(() {
      _open = false;
      _problem = null;
      _color = null;
      _name.clear();
    });
    widget.onTyped?.call('');
    widget.onColor?.call(null);
  }

  void _add() {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > longestTag) return;
    final tags = ref.read(tagsProvider);
    final Tag tag;
    try {
      tag =
          tagNamed(tags, name) ??
          ref
              .read(tagRepoProvider)
              .save(
                Tag(id: '', name: name, color: _color ?? nextTagColor(tags)),
                message: 'Added the tag "$name"',
              );
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    _close();
    widget.onAdded?.call(tag);
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return TagPill(
        '+ Tag',
        dashed: true,
        onTap: () => setState(() => _open = true),
      );
    }
    return ListenableBuilder(
      listenable: _name,
      builder: (context, _) {
        final length = _name.text.trim().length;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Row(
                spacing: 8,
                children: [
                  ColourButton(
                    colour: Color(
                      0xff000000 |
                          (_color ?? nextTagColor(ref.watch(tagsProvider))),
                    ),
                    what: 'the new tag',
                    onPicked: (color) {
                      setState(() => _color = rgbOf(color));
                      widget.onColor?.call(_color);
                    },
                  ),
                  Expanded(
                    child: Semantics(
                      label: 'New tag name',
                      child: TextInput(
                        controller: _name,
                        hint: 'New tag name',
                        // Text from before leaves the focus to the first field.
                        autofocus: widget.text.isEmpty,
                        onChanged: widget.onTyped,
                        onSubmitted: (_) => _add(),
                      ),
                    ),
                  ),
                  Btn(
                    'Add',
                    primary: true,
                    onPressed: length == 0 || length > longestTag ? null : _add,
                  ),
                  IconBtn(Icons.close, label: 'Cancel', onPressed: _close),
                ],
              ),
            ),
            if (length > longestTag)
              const Text('A tag can have up to $longestTag letters.'),
            if (_problem case final problem?) Problem(problem),
          ],
        );
      },
    );
  }
}
