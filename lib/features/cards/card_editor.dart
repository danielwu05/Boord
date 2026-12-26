import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/confirm.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../review/tags.dart';
import 'new_tag.dart';

/// Opens a dialog to edit [card], or to add cards, first to [topicId].
///
/// Returns the card when the user deleted it, so that the caller can offer to
/// bring it back.
Future<Flashcard?> showCardEditor(
  BuildContext context, {
  Flashcard? card,
  String? topicId,
}) async {
  final draft = _Draft(card, topicId);
  while (true) {
    final deleted = await showBorrdDialog<Flashcard>(
      context,
      title: card == null ? 'New card' : 'Edit card',
      builder: (_) => _CardEditor(draft: draft),
    );
    if (deleted != null || draft.isClean || !context.mounted) return deleted;
    // However the dialog was closed, typed text is not dropped silently.
    final discard = await confirm(
      context,
      title: card == null ? 'Discard this card?' : 'Discard your changes?',
      text: 'What you typed is not saved yet.',
      action: 'Discard',
    );
    if (discard || !context.mounted) return null;
  }
}

/// What the editor holds. It outlives the dialog, so that a dialog closed by
/// accident can open again with it.
class _Draft {
  _Draft(this.base, String? topicId)
    : front = base?.front ?? '',
      back = base?.back ?? '',
      topicId = base?.topicId ?? topicId,
      tags = [...?base?.tags];

  /// The card as it was when the editor opened, or null for a new one.
  final Flashcard? base;

  String front, back;
  String? topicId;
  String newTopic = '';
  List<String> tags;
  bool done = false;

  bool get isClean {
    if (done) return true;
    final card = base;
    if (card == null) {
      return front.trim().isEmpty &&
          back.trim().isEmpty &&
          newTopic.trim().isEmpty;
    }
    return front == card.front &&
        back == card.back &&
        topicId == card.topicId &&
        tags.length == card.tags.length &&
        tags.toSet().containsAll(card.tags);
  }
}

class _CardEditor extends ConsumerStatefulWidget {
  const _CardEditor({required this.draft});

  final _Draft draft;

  @override
  ConsumerState<_CardEditor> createState() => _CardEditorState();
}

/// Stands for a topic that is made together with the card.
const _newTopic = '+';

class _CardEditorState extends ConsumerState<_CardEditor> {
  _Draft get _draft => widget.draft;

  late final _front = TextEditingController(text: _draft.front);
  late final _back = TextEditingController(text: _draft.back);
  final _frontFocus = FocusNode();
  String? _saved;

  @override
  void initState() {
    super.initState();
    final topics = ref.read(topicsProvider);
    if (topics.byId(_draft.topicId) == null && _draft.topicId != _newTopic) {
      _draft.topicId = _draft.base != null
          ? _draft.base!.topicId
          : switch (topics.length) {
              0 => _newTopic,
              1 => topics.single.id,
              _ => null,
            };
    }
  }

  @override
  void dispose() {
    _front.dispose();
    _back.dispose();
    _frontFocus.dispose();
    super.dispose();
  }

  bool _hasTopic(List<Topic> topics) => _draft.topicId == _newTopic
      ? _draft.newTopic.trim().isNotEmpty
      // An old card may keep a topic that no longer exists.
      : topics.byId(_draft.topicId) != null ||
            (_draft.base != null && _draft.topicId == _draft.base!.topicId);

  void _save() {
    final base = _draft.base;
    final front = _draft.front.trim(), back = _draft.back.trim();
    ref.read(reposProvider).commit(
      base == null
          ? 'Added a card to "${_topicName()}"'
          : 'Changed a card in "${_topicName()}"',
      (batch) {
        final card = Flashcard(
          id: base?.id ?? '',
          topicId: _topicFor(batch),
          front: front,
          back: back,
          tags: _draft.tags,
        );
        batch.save(card, base: base);
      },
    );
  }

  Topic? _topicNamed(String name) {
    for (final topic in ref.read(topicsProvider)) {
      if (topic.name.toLowerCase() == name.toLowerCase()) return topic;
    }
    return null;
  }

  String _topicName() => _draft.topicId == _newTopic
      ? _draft.newTopic.trim()
      : ref.read(topicsProvider).byId(_draft.topicId)?.name ?? 'no topic';

  String _topicFor(Batch batch) {
    if (_draft.topicId != _newTopic) return _draft.topicId!;
    final name = _draft.newTopic.trim();
    final topic = _topicNamed(name) ?? batch.save(Topic(id: '', name: name));
    return topic.id;
  }

  void _saveAndClose() {
    _save();
    _draft.done = true;
    Navigator.pop(context);
  }

  /// Keeps the topic and tags, which are often the same.
  void _saveAndAddAnother() {
    _save();
    final name = _topicName();
    if (_draft.topicId == _newTopic) {
      _draft
        ..topicId = _topicNamed(name)?.id
        ..newTopic = '';
    }
    setState(() {
      _draft
        ..front = ''
        ..back = '';
      _front.clear();
      _back.clear();
      _saved = 'Added to $name.';
    });
    _frontFocus.requestFocus();
  }

  void _delete() {
    // The newest version, so that undo brings back all of it.
    final card =
        ref.read(flashcardRepoProvider).get(_draft.base!.id) ?? _draft.base!;
    ref
        .read(flashcardRepoProvider)
        .delete(card.id, message: 'Deleted a card from "${_topicName()}"');
    _draft.done = true;
    Navigator.pop(context, card);
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final tags = ref.watch(tagsProvider);
    final isNew = _draft.base == null;
    final complete =
        _draft.front.trim().isNotEmpty &&
        _draft.back.trim().isNotEmpty &&
        _hasTopic(topics);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Front',
          child: TextInput(
            controller: _front,
            focusNode: _frontFocus,
            hint: 'The question',
            maxLines: 2,
            autofocus: true,
            onChanged: (text) => setState(() {
              _draft.front = text;
              _saved = null;
            }),
          ),
        ),
        Field(
          label: 'Back',
          child: TextInput(
            controller: _back,
            hint: 'The answer',
            maxLines: 2,
            onChanged: (text) => setState(() => _draft.back = text),
          ),
        ),
        if (topics.isNotEmpty)
          Field(
            label: 'Topic',
            child: SelectInput<String>(
              options: [
                for (final topic in topics) (topic.id, topic.name),
                (_newTopic, 'New topic'),
              ],
              value: _draft.topicId,
              hint: 'Choose a topic',
              onChanged: (id) => setState(() => _draft.topicId = id),
            ),
          ),
        if (_draft.topicId == _newTopic)
          Field(
            label: 'Name of the new topic',
            child: TextInput(
              initialValue: _draft.newTopic,
              hint: 'What the cards are about',
              onChanged: (text) => setState(() => _draft.newTopic = text),
            ),
          ),
        Field(
          label: 'Tags',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final tag in tags)
                TagPill(
                  tag.name,
                  dotColor: tagColor(context, tag),
                  selected: _draft.tags.contains(tag.id),
                  onTap: () => setState(() => _toggle(tag.id)),
                ),
              NewTag(
                onAdded: (tag) => setState(() {
                  if (!_draft.tags.contains(tag.id)) _toggle(tag.id);
                }),
              ),
            ],
          ),
        ),
        if (_saved case final saved?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(liveRegion: true, child: Text(saved)),
          )
        else if (!complete)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'A card needs a front, a back and a topic.',
              style: quiet,
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              'Save',
              primary: true,
              onPressed: complete ? _saveAndClose : null,
            ),
            if (isNew)
              Btn(
                'Save and add another',
                onPressed: complete ? _saveAndAddAnother : null,
              )
            else
              Btn('Delete card', onPressed: _delete),
          ],
        ),
      ],
    );
  }

  void _toggle(String tagId) => _draft.tags = _draft.tags.contains(tagId)
      ? [
          for (final id in _draft.tags)
            if (id != tagId) id,
        ]
      : [..._draft.tags, tagId];
}
