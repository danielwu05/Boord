import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/card_files/anki_write.dart';
import '../../data/card_files/card_file.dart';
import '../../data/card_files/card_import.dart';
import '../../data/card_files/card_texts.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../platform/files.dart';
import '../../shell/lock_providers.dart';
import '../../shell/pick_topic.dart';
import '../../shell/problem.dart';
import '../../shell/tag_picker.dart';
import '../../shell/new_tag.dart';
import '../../shell/tags.dart';
import '../../shell/undo.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../review/when.dart' show count;
import 'deck_view.dart' show shortText;

/// Adds cards from a file. Ends with a message and a way to undo it.
Future<void> showCardImport(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Import flashcards',
  builder: (_) => const _Import(),
);

/// Writes cards to a file.
Future<void> showCardExport(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Export flashcards',
  builder: (_) => const _Export(),
);

class _Import extends ConsumerStatefulWidget {
  const _Import();

  @override
  ConsumerState<_Import> createState() => _ImportState();
}

class _ImportState extends ConsumerState<_Import> {
  List<FileCard>? _cards;
  String _name = '';
  String? _problem, _done;
  bool _busy = false;

  Topic? _into;
  List<String> _tags = const [];
  String _newTag = '';
  int? _newTagColor;
  SameCard _same = SameCard.skip;
  bool _reviews = true;

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _problem = _done = null;
    });
    try {
      final file = await ref
          .read(filesProvider)
          .pick(const []); // Android hides endings it does not know.
      if (file != null) {
        final cards = await compute(_read, file);
        if (!mounted) return;
        _cards = cards;
        _name = file.name;
      }
    } on FilesException catch (error) {
      _problem = error.message;
    } on CardFileException catch (error) {
      _problem = error.message;
    } catch (_) {
      _problem = 'This file could not be read.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _import() {
    final repos = ref.read(reposProvider);
    final cards = _cards!;
    final dot = _name.lastIndexOf('.');
    final CardImport done;
    try {
      var tags = _tags;
      if (_newTag.trim().isNotEmpty) {
        final tag = repos.commit(
          'Added the tag "${_newTag.trim()}"',
          (batch) => typedTag(
            batch,
            ref.read(tagsProvider),
            _newTag.trim(),
            _newTagColor,
          ),
        );
        tags = {...tags, tag.id}.toList();
      }
      done = importCards(
        repos,
        cards,
        topicId: _into?.id,
        tags: tags,
        same: _same,
        withReviews: _reviews,
        fallbackTopic: dot > 0 ? _name.substring(0, dot) : _name,
        message: 'Imported cards from "$_name"',
        nextColor: nextTagColor,
      );
    } catch (error) {
      setState(() => _problem = 'Nothing was imported. $error');
      return;
    }
    final text = [
      if (done.added > 0 || done.updated == 0)
        '${count(done.added, 'card')} added',
      if (done.updated > 0) '${fmt(done.updated)} updated',
      if (done.skipped > 0) '${fmt(done.skipped)} skipped',
    ].join(', ');
    if (done.made.isEmpty) {
      // Nothing to undo, so it is said here.
      return setState(() {
        _cards = null;
        _done = '$text.';
      });
    }
    final root = Navigator.of(context, rootNavigator: true);
    root.pop();
    showUndo(
      root.context,
      text,
      () => undoImport(repos, done, message: 'Undid the import of "$_name"'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    final cards = _cards;
    final reviews = cards?.fold(0, (sum, c) => sum + c.reviews.length) ?? 0;
    final topics = {
      for (final card in cards ?? const <FileCard>[])
        if (card.topic.isNotEmpty) card.topic,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (cards == null)
          Text(
            'From Anki (.apkg, .colpkg), a spreadsheet (.csv, .tsv), Quizlet '
            '(text with tabs), JSON, or Markdown with lines that start with '
            'Q: and A:. Pictures and sounds are not imported.',
            style: quiet,
          )
        else ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListRow(
                text: _name,
                sub: [
                  count(cards.length, 'card'),
                  if (reviews > 0) count(reviews, 'review'),
                ].join(' · '),
                trailing: Btn(
                  'Other file',
                  small: true,
                  onPressed: _busy ? null : _choose,
                ),
              ),
              for (final card in cards.take(3))
                ListRow(text: shortText(card.front), sub: shortText(card.back)),
              MoreLine(cards.length - 3),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListRow(
                text: _into == null
                    ? topics.isEmpty
                          ? 'Into a new deck with the name of the file'
                          : 'Into the decks of the file'
                    : 'Into ${_into!.name}',
                sub: _into != null || topics.isEmpty
                    ? null
                    : '${topics.take(3).join(', ')}'
                          '${topics.length > 3 ? ' + ${topics.length - 3} more' : ''}',
                trailing: Btn(
                  _into == null ? 'Choose a deck' : 'Undo choice',
                  small: true,
                  onPressed: () async {
                    final topic = _into == null
                        ? await pickTopic(context)
                        : null;
                    if (mounted) setState(() => _into = topic);
                  },
                ),
              ),
            ],
          ),
          Field(
            label: 'Tags for every card',
            child: TagPicker(
              selected: _tags,
              onChanged: (tags) => setState(() => _tags = tags),
              text: _newTag,
              color: _newTagColor,
              onTyped: (text) => setState(() => _newTag = text),
              onColor: (color) => setState(() => _newTagColor = color),
            ),
          ),
          Field(
            label: 'If a card is already in the deck',
            child: Seg<SameCard>(
              options: const [
                (SameCard.skip, 'Skip it'),
                (SameCard.update, 'Update it'),
                (SameCard.keepBoth, 'Keep both'),
              ],
              value: _same,
              onChanged: (same) => setState(() => _same = same),
            ),
          ),
          if (reviews > 0)
            CheckRow(
              value: _reviews,
              text: 'Keep the review history',
              sub: 'Cards are then due by what you already know',
              onChanged: (on) => setState(() => _reviews = on),
            ),
        ],
        if (_done case final done?)
          Semantics(liveRegion: true, child: Text(done)),
        if (_problem case final problem?) Problem(problem),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (cards == null)
              Btn(
                _busy ? 'Reading the file' : 'Choose a file',
                primary: true,
                onPressed: _busy ? null : _choose,
              )
            else
              Btn(
                'Import ${count(cards.length, 'card')}',
                primary: true,
                onPressed: _busy || _newTag.trim().length > longestTag
                    ? null
                    : _import,
              ),
            Btn(
              _done == null ? 'Cancel' : 'Close',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    );
  }
}

enum _Format {
  anki('Anki', 'apkg', 'Opens in Anki. The cards are new there'),
  csv('CSV', 'csv', 'For spreadsheets, with topics and tags'),
  text('Text', 'txt', 'Question, tab, answer. For Quizlet'),
  json('JSON', 'json', 'For other programs, with topics and tags'),
  markdown('Markdown', 'md', 'To read and edit as text');

  const _Format(this.label, this.ending, this.about);

  final String label, ending, about;
}

class _Export extends ConsumerStatefulWidget {
  const _Export();

  @override
  ConsumerState<_Export> createState() => _ExportState();
}

class _ExportState extends ConsumerState<_Export> {
  var _format = _Format.anki;
  String? _topicId, _tagId, _problem;
  bool _busy = false, _saved = false;

  List<Flashcard> get _cards => [
    for (final card in ref.read(flashcardsProvider))
      if ((_topicId == null || card.topicId == _topicId) &&
          (_tagId == null || card.tags.contains(_tagId)))
        card,
  ];

  Future<void> _export() async {
    final topics = {for (final t in ref.read(topicsProvider)) t.id: t.name};
    final tags = {for (final t in ref.read(tagsProvider)) t.id: t.name};
    final cards = _cards;
    final now = ref.read(clockProvider).now();
    final out = [
      for (final card in cards)
        FileCard(
          topic: topics[card.topicId] ?? '',
          front: card.front,
          back: card.back,
          tags: [for (final id in card.tags) ?tags[id]],
        ),
    ];
    final ids = [for (final card in cards) card.id];
    final format = _format;
    setState(() {
      _busy = true;
      _saved = false;
      _problem = null;
    });
    try {
      final bytes = await compute(_write, (format, out, ids, now));
      if (!mounted) return;
      final name = topics[_topicId] ?? tags[_tagId] ?? 'borrd cards';
      _saved = await ref
          .read(filesProvider)
          .save(
            '${name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-')}'
            '.${format.ending}',
            bytes,
          );
    } on FilesException catch (error) {
      _problem = error.message;
    } catch (_) {
      _problem = 'The file could not be made.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _set(VoidCallback change) => setState(() {
    change();
    _saved = false;
  });

  @override
  Widget build(BuildContext context) {
    final quiet = body(context, size: 13.6, color: BorrdTheme.of(context).mute);
    ref.watch(flashcardsProvider);
    final topic = ref.watch(topicsProvider).byId(_topicId);
    final tags = ref.watch(tagsProvider);
    final cards = _cards.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Field(
          label: 'Format',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Seg<_Format>(
                options: [
                  for (final format in _Format.values) (format, format.label),
                ],
                value: _format,
                onChanged: (format) => _set(() => _format = format),
              ),
              Text(_format.about, style: quiet),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListRow(
              text: topic?.name ?? 'All decks',
              trailing: Btn(
                topic == null ? 'Choose a deck' : 'All decks',
                small: true,
                onPressed: () async {
                  final picked = topic == null
                      ? await pickTopic(context)
                      : null;
                  if (mounted) _set(() => _topicId = picked?.id);
                },
              ),
            ),
          ],
        ),
        if (tags.isNotEmpty)
          Field(
            label: 'Only cards with the tag',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in tags)
                  TagPill(
                    tag.name,
                    dotColor: tagColor(tag),
                    selected: _tagId == tag.id,
                    onTap: () =>
                        _set(() => _tagId = _tagId == tag.id ? null : tag.id),
                  ),
              ],
            ),
          ),
        if (_problem case final problem?) Problem(problem),
        if (_saved)
          Semantics(
            liveRegion: true,
            child: const Text('Saved. Anyone who has the file can read it.'),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              _busy
                  ? 'Making the file'
                  : cards == 0
                  ? 'No cards to export'
                  : 'Export ${count(cards, 'card')}',
              primary: true,
              onPressed: _busy || cards == 0 ? null : _export,
            ),
            Btn(
              _saved ? 'Close' : 'Cancel',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    );
  }
}

// In the background, since big files take seconds.

List<FileCard> _read(PickedFile file) => readCardFile(file.name, file.bytes);

Uint8List _write((_Format, List<FileCard>, List<String>, DateTime) work) {
  final (format, cards, ids, now) = work;
  return switch (format) {
    _Format.anki => writeAnki(cards, ids, now),
    // The mark tells Excel that it is UTF-8.
    _Format.csv => utf8.encode('\ufeff${writeCardTable(cards)}'),
    _Format.text => utf8.encode(writeCardLines(cards)),
    _Format.json => utf8.encode(writeCardJson(cards)),
    _Format.markdown => utf8.encode(writeCardMarkdown(cards)),
  };
}
