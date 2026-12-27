import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../review/queue.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../shell/undo.dart';
import '../../ui/ui.dart';
import 'card_run.dart';
import 'cards_part.dart';
import 'drafts.dart';
import 'due.dart';
import 'topic_run.dart';
import 'topics_part.dart';
import 'when.dart';

/// Today's session: cards, then topics.
///
/// It opens the cards for [ItemKind.card] as argument, the topics for
/// [ItemKind.topic], and the given topics for a `List<Topic>`, due or not.
class ReviewPage extends ConsumerStatefulWidget {
  const ReviewPage({super.key});

  @override
  ConsumerState<ReviewPage> createState() => _ReviewPageState();
}

typedef _TopicPlan = ({
  List<String> ids,
  String first,
  Map<String, ReviewMethod> methods,
});

class _ReviewPageState extends ConsumerState<ReviewPage> {
  bool _started = false;
  bool _wantsTopics = false;
  bool _inCards = false;
  _TopicPlan? _topics;
  String? _message;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final kind = argsOf<ItemKind>(context);
    final topics = argsOf<List<Topic>>(context) ?? const [];
    _inCards = kind == ItemKind.card;
    _wantsTopics = kind == ItemKind.topic;
    final ids = {for (final topic in topics) topic.id}.toList();
    if (ids.isNotEmpty) {
      _topics = (ids: ids, first: ids.first, methods: _lastMethods(ids));
    }
  }

  /// Topics that are not due have no suggestion in the queue.
  Map<String, ReviewMethod> _lastMethods(List<String> ids) {
    final history = ref.read(reviewHistoryProvider);
    final now = ref.read(clockProvider).now();
    return {
      for (final id in ids)
        if (history.lastReview(ItemKind.topic, id, now) case final last?)
          id: last.method,
    };
  }

  void _startTopics(ReviewQueue queue, String first) {
    _message = null;
    _topics = (
      ids: [for (final item in queue.dueTopics) item.itemId],
      first: first,
      methods: {for (final i in queue.dueTopics) i.itemId: i.method},
    );
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(dueProvider);
    if (queue == null) return const PageTop(title: 'Review session');
    if (_wantsTopics) {
      _wantsTopics = false;
      if (queue.dueTopics.isNotEmpty) {
        // An unfinished text goes first.
        final drafts = ref.read(draftsProvider);
        final ids = queue.dueTopics.map((item) => item.itemId);
        _startTopics(
          queue,
          ids.firstWhere(drafts.has, orElse: () => ids.first),
        );
      }
    }
    if (_topics case final plan?) {
      return TopicRun(
        topicIds: plan.ids,
        first: plan.first,
        methods: plan.methods,
        onBack: () => setState(() => _topics = null),
        onDone: (graded) => setState(() {
          _topics = null;
          final allDone = ref.read(reviewQueueProvider).dueTopics.isEmpty;
          _message = graded == 0
              ? null
              : 'Reviewed ${count(graded, 'topic')}. '
                    '${allDone ? 'Every topic is reviewed for today. ' : ''}'
                    'Nice work.';
        }),
      );
    }
    if (_inCards) {
      return CardRun(
        backLabel: 'Session',
        onBack: () => setState(() => _inCards = false),
        after: queue.dueTopics.isEmpty
            ? null
            : Btn(
                'Go on to ${count(queue.dueTopics.length, 'topic')}',
                icon: Icons.arrow_forward,
                primary: true,
                onPressed: () {
                  hideUndo(context);
                  setState(() {
                    _inCards = false;
                    _wantsTopics = true;
                  });
                },
              ),
      );
    }

    final minutes =
        cardMinutes(queue.dueCards.length) +
        watchTopicMinutes(ref, queue.dueTopics);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Review session',
          sub: minutes == 0 ? null : 'about ${minutesText(minutes)} in total',
        ),
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Semantics(liveRegion: true, child: Text(message)),
          ),
        TwoCol(
          first: CardsPart(
            queue: queue,
            onStart: () {
              hideUndo(context);
              setState(() {
                _message = null;
                _inCards = true;
              });
            },
          ),
          second: TopicsPart(
            queue: queue,
            onStart: (id) {
              hideUndo(context);
              setState(() => _startTopics(queue, id));
            },
          ),
        ),
      ],
    );
  }
}
