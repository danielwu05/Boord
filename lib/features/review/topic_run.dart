import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'controls.dart';
import 'drafts.dart';
import 'topic_material.dart';
import 'topic_parts.dart';
import 'when.dart';

/// Reviews topics one after the other, in place of the page that starts it.
class TopicRun extends ConsumerStatefulWidget {
  const TopicRun({
    super.key,
    required this.topicIds,
    required this.first,
    required this.methods,
    required this.onBack,
    required this.onDone,
  });

  final List<String> topicIds;

  /// The one of [topicIds] to begin with.
  final String first;

  /// The suggested method by topic id.
  final Map<String, ReviewMethod> methods;

  final VoidCallback onBack;

  /// Called when no topic is left, with the number that was graded.
  final ValueChanged<int> onDone;

  @override
  ConsumerState<TopicRun> createState() => _TopicRunState();
}

/// A review by writing can take long. After more, the user was away.
const _longestAnswer = Duration(hours: 1);

class _TopicRunState extends ConsumerState<TopicRun> with StepGuard {
  late String _id;
  final _graded = <String>{};

  /// The last review of each topic when the run began, by topic id.
  late final Map<String, String?> _lastBefore;

  /// The topics of this run without those that were reviewed or deleted
  /// elsewhere meanwhile.
  late int _total;
  final _chosen = <String, ReviewMethod>{};
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  late final AppLifecycleListener _lifecycle;

  late DateTime _shownAt;
  bool _compared = false;
  int? _answerMs, _confidence;

  /// Why the last grade was not saved.
  String? _problem;

  /// The quiz of this topic, fixed while it is shown.
  List<String>? _prompts;
  int _step = 0;

  TopicDrafts get _drafts => ref.read(draftsProvider);
  DateTime get _now => ref.read(clockProvider).now();

  @override
  void initState() {
    super.initState();
    _lastBefore = {for (final id in widget.topicIds) id: _lastReview(id)};
    _open(widget.first);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _drafts.flush();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  String? _lastReview(String topicId) => ref
      .read(reviewHistoryProvider)
      .lastReview(ItemKind.topic, topicId, _now)
      ?.id;

  /// Whether the topic still waits for its review. It may have got one on
  /// another device, whose time can lie before the start of this run.
  bool _isLeft(String topicId) =>
      !_graded.contains(topicId) &&
      ref.read(topicsProvider).byId(topicId) != null &&
      _lastReview(topicId) == _lastBefore[topicId];

  void _open(String topicId) {
    _id = topicId;
    _total =
        _graded.length +
        widget.topicIds.where((id) => id == topicId || _isLeft(id)).length;
    _text.text = _drafts.textFor(topicId);
    if (_drafts.has(topicId)) _chosen[topicId] = ReviewMethod.blurt;
    _restart();
    // The notes were seen already, so it goes on with the grades.
    if (_drafts.comparedOf(topicId) case final compared?) {
      _compared = true;
      _answerMs = compared.answerMs;
      _confidence = compared.confidence;
    }
    settle();
  }

  void _restart() {
    _shownAt = _now;
    _compared = false;
    _answerMs = _confidence = null;
    _prompts = null;
    _problem = null;
    _step++;
  }

  // A key press can arrive before the frame of the step it follows, so both
  // steps say which topic they were built for.

  void _compare(String topicId, ReviewMethod method, [int? confidence]) {
    if (settling || topicId != _id || _compared) return;
    setState(() {
      _answerMs = answerTime(_shownAt, _now, _longestAnswer);
      _confidence = confidence;
      if (method == ReviewMethod.blurt) {
        _drafts.setCompared(_id, (
          answerMs: _answerMs,
          confidence: _confidence,
        ));
      }
      _compared = true;
      _step++;
    });
    settle();
  }

  void _grade(String topicId, ReviewMethod method, int grade) {
    if (settling || topicId != _id || _graded.contains(_id)) return;
    final topic = ref.read(topicRepoProvider).get(_id);
    if (topic == null) return;
    final now = _now;
    try {
      ref
          .read(reviewRepoProvider)
          .save(
            Review(
              id: '',
              itemId: _id,
              kind: ItemKind.topic,
              grade: grade,
              at: now,
              answerMs: _compared
                  ? _answerMs
                  : answerTime(_shownAt, now, _longestAnswer),
              confidence: _confidence,
              method: method,
            ),
            message: 'Reviewed "${topic.name}": ${gradeNames[grade]}',
          );
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    _graded.add(_id);
    _drafts.remove(_id);
    _goOn();
  }

  /// Opens the next topic that is left, or ends the run.
  void _goOn() {
    for (final id in widget.topicIds) {
      if (!_isLeft(id)) continue;
      setState(() => _open(id));
      return;
    }
    widget.onDone(_graded.length);
  }

  Future<void> _leave() async {
    if (!_graded.contains(_id) && _drafts.has(_id)) {
      _drafts.flush();
      final keep = await askAboutText(
        context,
        isStored: _drafts.problem.value == null,
      );
      if (keep == null || !mounted) return;
      keep ? _drafts.flush() : _drafts.remove(_id);
    }
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final topic = ref.watch(topicsProvider.select((all) => all.byId(_id)));
    if (topic == null) return _gone();
    final material = TopicMaterial(
      topic: topic,
      sessions: ref.watch(studySessionsProvider),
      cards: ref.watch(flashcardsProvider),
    );
    final method =
        _chosen[_id] ??
        material.methodFor(widget.methods[_id] ?? ReviewMethod.blurt);
    final problem = material.problem(method);
    final grading = problem == null && (_compared || method.isRating);
    final id = topic.id;
    final place = _graded.length + 1;

    return OnBack(
      onBack: _leave,
      child: ReviewKeys(
        step: _step,
        onReveal: problem != null || grading
            ? null
            : () => _compare(id, method),
        onConfidence: problem != null || grading || !method.isRecall
            ? null
            : (sure) => _compare(id, method, sure),
        onGrade: grading ? (grade) => _grade(id, method, grade) : null,
        field: method == ReviewMethod.blurt && problem == null && !_compared
            ? _textFocus
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageTop(
              title: 'Review session',
              actions: [
                Btn(
                  'All topics',
                  icon: Icons.arrow_back,
                  small: true,
                  onPressed: _leave,
                ),
              ],
            ),
            Block(
              title: 'Topic ${full(place)} of ${full(_total)} · ${topic.name}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProgressBar(place / _total, accent: true, label: 'Progress'),
                  const SizedBox(height: 14),
                  Field(label: 'How to review it', child: _methods(method)),
                  if (problem != null)
                    MethodProblem(
                      text: problem,
                      others: material.usable,
                      onPick: _pick,
                    )
                  else ...[
                    if (_compared)
                      _comparison(method, material)
                    else
                      _prompt(method, material, topic),
                    if (grading) _grades(id, method),
                  ],
                  // Also when the first letter of another text is typed.
                  ListenableBuilder(
                    listenable: Listenable.merge([_drafts.problem, _text]),
                    builder: (context, _) {
                      final text =
                          _problem ??
                          (_drafts.has(id) ? _drafts.problem.value : null);
                      return text == null ? const SizedBox() : Problem(text);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _methods(ReviewMethod method) => Seg<ReviewMethod>(
    options: [
      for (final MapEntry(:key, :value) in methodNames.entries) (key, value),
    ],
    value: method,
    onChanged: _pick,
  );

  void _pick(ReviewMethod method) {
    setState(() {
      _chosen[_id] = method;
      _drafts.setCompared(_id, null);
      _restart();
    });
    settle();
  }

  Widget _prompt(ReviewMethod method, TopicMaterial material, Topic topic) {
    Widget button(String label) => Align(
      alignment: Alignment.centerLeft,
      child: Btn(
        label,
        primary: true,
        onPressed: () => _compare(topic.id, method),
      ),
    );
    final parts = switch (method) {
      ReviewMethod.blurt => [
        Text(
          'Write down everything you remember about ${topic.name}. '
          "Don't look at your notes yet.",
        ),
        Semantics(
          label: 'What you remember',
          child: TextInput(
            key: ValueKey(_id),
            controller: _text,
            maxLines: 7,
            focusNode: _textFocus,
            hint: 'Key ideas, formulas, examples…',
            onChanged: (text) => _drafts.write(_id, text),
          ),
        ),
        if (material.notes.isEmpty)
          const Text('This topic has no notes yet, so you compare with cards.'),
        button(
          material.notes.isEmpty
              ? 'Compare with my cards'
              : 'Compare with my notes',
        ),
      ],
      ReviewMethod.quiz => [
        const Text('Answer each one in your head, then check.'),
        PromptList(cards: _quiz(material), withAnswers: false),
        button('Show answers'),
      ],
      ReviewMethod.notes => [
        const Text(
          'Re-read your notes, then look away and say the main points out '
          'loud.',
        ),
        NoteList(material.notes),
        button("I've re-read them"),
      ],
      _ => [Text('How well do you still know ${topic.name}?')],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        ...parts,
        if (method.isRecall)
          ConfidenceBar(onPick: (sure) => _compare(topic.id, method, sure)),
        if (method == ReviewMethod.quiz)
          const KeyHint(
            'Keys: Space or Enter shows the answers. '
            'G, U, F or S says how sure you are.',
          )
        else if (method == ReviewMethod.notes)
          const KeyHint('Keys: Space or Enter goes on.'),
      ],
    );
  }

  Widget _comparison(ReviewMethod method, TopicMaterial material) =>
      switch (method) {
        ReviewMethod.blurt => Comparison(
          written: _text.text.trim(),
          material: material,
        ),
        ReviewMethod.quiz => PromptList(
          cards: _quiz(material),
          withAnswers: true,
        ),
        _ => const Text('Did you get the main points?'),
      };

  /// The same questions before and after showing the answers.
  List<Flashcard> _quiz(TopicMaterial material) {
    final history = ref.read(reviewHistoryProvider);
    final engine = ref.read(reviewEngineProvider);
    final now = _now;
    _prompts ??= [
      for (final card in material.prompts((card) {
        final state = history.stateOf(ItemKind.card, card.id, engine, now);
        return state == null ? null : engine.recall(state, now);
      }))
        card.id,
    ];
    return _prompts!.map(material.cards.byId).nonNulls.toList();
  }

  Widget _grades(String topicId, ReviewMethod method) {
    final now = _now;
    final history = ref.watch(reviewHistoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_compared) ...[
          const SizedBox(height: 14),
          Text('How did it go?', style: body(context, weight: FontWeight.w700)),
        ],
        const SizedBox(height: 10),
        if (method != ReviewMethod.blurt && _drafts.has(topicId))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Your written text is not used here. Grading deletes it.',
                  ),
                ),
                Btn(
                  'Back to writing',
                  small: true,
                  onPressed: () => _pick(ReviewMethod.blurt),
                ),
              ],
            ),
          ),
        GradeBar(
          next: ref
              .watch(examDuesProvider)
              .preview(
                ItemKind.topic,
                topicId,
                history.reviewsOf(ItemKind.topic, topicId),
                now,
              ),
          now: now,
          onGrade: (grade) => _grade(topicId, method, grade),
        ),
        const KeyHint('Keys: 1 to 4 for the grades.'),
      ],
    );
  }

  /// The topic was deleted meanwhile, for example on another device.
  Widget _gone() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageTop(title: 'Review session'),
      const Empty('This topic was deleted.'),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Go on', primary: true, onPressed: _goOn),
      ),
    ],
  );
}

extension on ReviewMethod {
  bool get isRating => this == ReviewMethod.rate;

  /// Whether the user answers from memory before comparing.
  bool get isRecall => this == ReviewMethod.blurt || this == ReviewMethod.quiz;
}
