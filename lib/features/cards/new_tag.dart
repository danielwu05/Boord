import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';

/// "Tag" with a plus, which turns into a text box for the name of a new tag.
class NewTag extends ConsumerStatefulWidget {
  const NewTag({super.key, this.onAdded});

  /// Also called with an existing tag when it has the typed name.
  final ValueChanged<Tag>? onAdded;

  @override
  ConsumerState<NewTag> createState() => _NewTagState();
}

class _NewTagState extends ConsumerState<NewTag> {
  static const _longest = 40;

  bool _open = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _close() => setState(() {
    _open = false;
    _name.clear();
  });

  void _add() {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > _longest) return;
    final tags = ref.read(tagsProvider);
    Tag? tag;
    for (final other in tags) {
      if (other.name.toLowerCase() == name.toLowerCase()) tag = other;
    }
    tag ??= ref
        .read(tagRepoProvider)
        .save(
          Tag(id: '', name: name, colorIndex: tags.length),
          message: 'Added the tag "$name"',
        );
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 220,
                  child: Semantics(
                    label: 'New tag name',
                    child: TextInput(
                      controller: _name,
                      hint: 'New tag name',
                      autofocus: true,
                      onSubmitted: (_) => _add(),
                    ),
                  ),
                ),
                Btn(
                  'Add',
                  small: true,
                  primary: true,
                  onPressed: length == 0 || length > _longest ? null : _add,
                ),
                Btn('Cancel', small: true, onPressed: _close),
              ],
            ),
            if (length > _longest)
              const Text('A tag can have up to $_longest letters.'),
          ],
        );
      },
    );
  }
}
