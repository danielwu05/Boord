import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/confirm.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../review/controls.dart';
import '../../shell/tags.dart';
import 'card_draft.dart';
import '../../shell/new_tag.dart';

/// Opens a dialog to edit [card], or to add cards, first to [topicId].
///
/// Returns the card when the user deleted it, so that the caller can offer to
/// bring it back.
Future<Flashcard?> showCardEditor(
  BuildContext context, {
  Flashcard? card,
  String? topicId,
}) async {
  // The page of [context] can be gone when the question below is answered.
  final root = Navigator.of(context, rootNavigator: true);
  final draft = CardDraft(
    card,
    ProviderScope.containerOf(context, listen: false).read(cardDraftsProvider),
    topicId: topicId,
  );
  while (true) {
    final deleted = await showBorrdDialog<Flashcard>(
      root.context,
      title: card == null ? 'New card' : 'Edit card',
      builder: (_) => _CardEditor(draft: draft),
    );
    if (deleted != null || draft.isClean || !root.mounted) return deleted;
    // However the dialog was closed, typed text is not dropped silently.
    final discard = await confirm(
      root.context,
      title: card == null ? 'Discard this card?' : 'Discard your changes?',
      text: 'What you typed is not saved yet.',
      action: 'Discard',
    );
    if (discard) draft.forget();
    if (discard || !root.mounted) return null;
  }
}

class _CardEditor extends ConsumerStatefulWidget {
  const _CardEditor({required this.draft});

  final CardDraft draft;

  @override
  ConsumerState<_CardEditor> createState() => _CardEditorState();
}

class _CardEditorState extends ConsumerState<_CardEditor> {
  CardDraft get _draft => widget.draft;

  late final _front = TextEditingController(text: _draft.front);
  late final _back = TextEditingController(text: _draft.back);
  final _frontFocus = FocusNode();
  late final AppLifecycleListener _lifecycle;
  String? _saved, _problem;

  /// Goes up when the fields start again with other text.
  int _round = 0;

  @override
  void initState() {
    super.initState();
    _pickTopic();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _draft.flush();
      },
    );
  }

  /// Fills in a likely topic when there is none. A chosen one that is gone is
  /// left to be chosen again, so that no card lands in another topic unseen.
  void _pickTopic() {
    final topics = ref.read(topicsProvider);
    final id = _draft.topicId, base = _draft.base;
    if (id == newTopicId || topics.byId(id) != null) return;
    // An old card may keep a topic that no longer exists.
    if (base != null && id == base.topicId) return;
    if (id != null) _draft.guessesTopic = false;
    _draft.topicId = topics.isEmpty
        ? newTopicId
        : topics.length == 1 && _draft.guessesTopic
        ? topics.single.id
        : null;
  }

  /// What to know about a draft that was typed before the app was closed.
  String _notice(List<Topic> topics) {
    final topic = _draft.topicId == newTopicId
        ? _draft.newTopic.trim()
        : topics.byId(_draft.topicId)?.name ?? '';
    final replaced = [
      for (final field in _draft.replaced)
        switch (field) {
          'topicId' => 'topic',
          _ => field,
        },
    ];
    final last = replaced.isEmpty ? '' : replaced.removeLast();
    return [
      'This was not saved last time.',
      if (_draft.base == null && topic.isNotEmpty) 'Its topic is "$topic".',
      if (last.isNotEmpty)
        'This card was changed since. Saving replaces its newer '
            '${replaced.isEmpty ? '' : '${replaced.join(', ')} and '}$last.',
    ].join(' ');
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _front.dispose();
    _back.dispose();
    _frontFocus.dispose();
    super.dispose();
  }

  bool _hasTopic(List<Topic> topics) => _draft.topicId == newTopicId
      ? _draft.newTopic.trim().isNotEmpty
      // An old card may keep a topic that no longer exists.
      : topics.byId(_draft.topicId) != null ||
            (_draft.base != null && _draft.topicId == _draft.base!.topicId);

  bool get _hasTexts =>
      _draft.front.trim().isNotEmpty && _draft.back.trim().isNotEmpty;

  /// Changes what the user sees, and keeps it for when the app is closed.
  void _change(VoidCallback change) => setState(() {
    change();
    _draft.keep();
  });

  /// False when nothing was saved. The buttons can be pressed again before the
  /// next frame, so this looks at the draft and not at what is shown.
  bool _save() {
    if (_draft.isDone ||
        !_hasTexts ||
        !_hasTopic(ref.read(topicsProvider)) ||
        !_tagFits) {
      return false;
    }
    final base = _draft.base;
    try {
      _draft.tags = ref.read(reposProvider).commit(
        base == null
            ? 'Added a card to "${_topicName()}"'
            : 'Changed a card in "${_topicName()}"',
        (batch) {
          final card = Flashcard(
            id: base?.id ?? '',
            topicId: _topicFor(batch),
            front: _draft.front.trim(),
            back: _draft.back.trim(),
            tags: _tagsFor(batch),
          );
          return batch.save(card, base: base).tags;
        },
      );
    } catch (e) {
      setState(() {
        _saved = null;
        _problem = 'This could not be saved. $e';
      });
      return false;
    }
    _draft.newTag = '';
    _draft.newTagColor = null;
    return true;
  }

  bool get _tagFits => _draft.newTag.trim().length <= longestTag;

  /// With the tag whose name was typed but not added yet.
  List<String> _tagsFor(Batch batch) {
    final name = _draft.newTag.trim();
    if (name.isEmpty) return _draft.tags;
    final all = ref.read(tagsProvider);
    final tag =
        tagNamed(all, name) ??
        batch.save(
          Tag(
            id: '',
            name: name,
            colorIndex: _draft.newTagColor ?? nextTagColor(all),
          ),
        );
    return {..._draft.tags, tag.id}.toList();
  }

  Topic? _topicNamed(String name) {
    for (final topic in ref.read(topicsProvider)) {
      if (topic.name.toLowerCase() == name.toLowerCase()) return topic;
    }
    return null;
  }

  String _topicName() => _draft.topicId == newTopicId
      ? _draft.newTopic.trim()
      : ref.read(topicsProvider).byId(_draft.topicId)?.name ?? 'no topic';

  String _topicFor(Batch batch) {
    if (_draft.topicId != newTopicId) return _draft.topicId!;
    final name = _draft.newTopic.trim();
    final topic = _topicNamed(name) ?? batch.save(Topic(id: '', name: name));
    return topic.id;
  }

  void _saveAndClose() {
    if (!_save()) return;
    _close();
  }

  void _close([Flashcard? deleted]) {
    _draft
      ..isDone = true
      ..forget();
    Navigator.pop(context, deleted);
  }

  /// Keeps the topic and tags, which are often the same.
  void _saveAndAddAnother() {
    if (!_save()) return;
    final name = _topicName();
    if (_draft.topicId == newTopicId) {
      _draft
        ..topicId = _topicNamed(name)?.id
        ..newTopic = '';
    }
    _draft
      ..front = ''
      ..back = ''
      ..isFromLastTime = false
      ..forget();
    _showDraft(saved: 'Added to $name.');
  }

  /// Shows a draft that was changed from here and not by typing.
  void _showDraft({String? saved}) {
    setState(() {
      _front.text = _draft.front;
      _back.text = _draft.back;
      _saved = saved;
      _problem = null;
      _round++;
    });
    _frontFocus.requestFocus();
  }

  void _discard() {
    _draft.discard();
    _pickTopic();
    _showDraft();
  }

  void _delete() {
    if (_draft.isDone) return;
    final Flashcard card;
    try {
      final repo = ref.read(flashcardRepoProvider);
      // The newest version, so that undo brings back all of it.
      card = repo.get(_draft.base!.id) ?? _draft.base!;
      repo.delete(card.id, message: 'Deleted a card from "${_topicName()}"');
    } catch (e) {
      return setState(() => _problem = 'This could not be deleted. $e');
    }
    _close(card);
  }

  @override
  Widget build(BuildContext context) {
    final topics = ref.watch(topicsProvider);
    final tags = ref.watch(tagsProvider);
    final isNew = _draft.base == null;
    final complete = _hasTexts && _hasTopic(topics);
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_draft.isFromLastTime)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(_notice(topics)),
                Btn('Discard it', small: true, onPressed: _discard),
              ],
            ),
          ),
        Field(
          label: 'Front',
          child: TextInput(
            controller: _front,
            focusNode: _frontFocus,
            hint: 'The question',
            maxLines: 2,
            autofocus: true,
            onChanged: (text) => _change(() {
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
            onChanged: (text) => _change(() => _draft.back = text),
          ),
        ),
        if (topics.isNotEmpty)
          Field(
            label: 'Topic',
            child: SelectInput<String>(
              options: [
                for (final topic in topics) (topic.id, topic.name),
                (newTopicId, 'New topic'),
              ],
              value: _draft.topicId,
              hint: 'Choose a topic',
              onChanged: (id) => _change(() => _draft.topicId = id),
            ),
          ),
        if (_draft.topicId == newTopicId)
          Field(
            label: 'Name of the new topic',
            child: TextInput(
              key: ValueKey(_round),
              initialValue: _draft.newTopic,
              hint: 'What the cards are about',
              onChanged: (text) => _change(() => _draft.newTopic = text),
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
                  dotColor: tagColor(tag),
                  selected: _draft.tags.contains(tag.id),
                  onTap: () => _change(() => _toggle(tag.id)),
                ),
              NewTag(
                key: ValueKey(_round),
                text: _draft.newTag,
                color: _draft.newTagColor,
                onTyped: (text) => _change(() => _draft.newTag = text),
                onColor: (color) => _change(() => _draft.newTagColor = color),
                onAdded: (tag) => _change(() {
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
        ValueListenableBuilder(
          valueListenable: _draft.problem,
          builder: (context, notStored, _) {
            final text = _problem ?? (_draft.isClean ? null : notStored);
            return text == null ? const SizedBox() : Problem(text);
          },
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              'Save',
              primary: true,
              onPressed: complete && _tagFits ? _saveAndClose : null,
            ),
            if (isNew)
              Btn(
                'Save and add another',
                onPressed: complete && _tagFits ? _saveAndAddAnother : null,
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
