import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/confirm.dart';
import '../../shell/nav.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// Names a new topic, or renames [topic]. Returns what was saved.
Future<Topic?> openTopicDialog(BuildContext context, [Topic? topic]) async {
  final name = TextEditingController(text: topic?.name);
  Topic? saved;
  while (true) {
    saved = await showBorrdDialog<Topic>(
      context,
      title: topic == null ? 'New topic' : 'Rename topic',
      builder: (_) => TopicNameForm(topic: topic, name: name),
    );
    final typed = name.text.trim();
    if (saved != null || typed == (topic?.name ?? '')) break;
    // It was closed with a name that is not saved.
    if (!context.mounted) break;
    final discard = await confirm(
      context,
      title: 'Discard the name you typed?',
      text: '"$typed" is not saved yet.',
      action: 'Discard',
    );
    if (discard || !context.mounted) break;
  }
  // The dialog still shows the text while it closes.
  Future.delayed(const Duration(seconds: 1), name.dispose);
  return saved;
}

/// Makes a topic and opens it.
Future<void> createTopic(BuildContext context) async {
  final topic = await openTopicDialog(context);
  if (topic != null && context.mounted) goTo(context, 'topics', args: topic);
}

/// What [openTopicDialog] shows. It closes with the saved topic.
class TopicNameForm extends ConsumerStatefulWidget {
  const TopicNameForm({super.key, this.topic, required this.name});

  final Topic? topic;
  final TextEditingController name;

  @override
  ConsumerState<TopicNameForm> createState() => _TopicNameFormState();
}

class _TopicNameFormState extends ConsumerState<TopicNameForm> {
  String? _problem;

  void _save() {
    final topic = widget.topic;
    final name = widget.name.text.trim();
    if (name.isEmpty) return setState(() => _problem = 'Write a name.');
    final taken = ref
        .read(topicsProvider)
        .any(
          (other) =>
              other.id != topic?.id &&
              other.name.trim().toLowerCase() == name.toLowerCase(),
        );
    if (taken) {
      return setState(() => _problem = 'You already have a topic "$name".');
    }
    final Topic saved;
    try {
      saved = ref
          .read(topicRepoProvider)
          .save(
            topic?.copyWith(name: name) ?? Topic(id: '', name: name),
            base: topic,
            message: topic == null
                ? 'Added the topic "$name"'
                : 'Renamed the topic "${topic.name}" to "$name"',
          );
    } catch (e) {
      return setState(() => _problem = 'This could not be saved. $e');
    }
    Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        label: 'Name',
        child: TextInput(
          controller: widget.name,
          autofocus: true,
          onSubmitted: (_) => _save(),
        ),
      ),
      if (_problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _problem!,
              style: body(context, weight: FontWeight.w700),
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn(
          widget.topic == null ? 'Add topic' : 'Save',
          primary: true,
          onPressed: _save,
        ),
      ),
    ],
  );
}

String cards(int count) => count == 1 ? '1 card' : '${full(count)} cards';

/// Deletes [topic] with its cards, after asking when it has any. Returns
/// whether it was deleted, and whether that can be undone by saving it again.
Future<({bool deleted, bool canUndo})> deleteTopic(
  BuildContext context,
  Topic topic,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  int count() => container
      .read(flashcardsProvider)
      .where((card) => card.topicId == topic.id)
      .length;
  final asked = count();
  if (asked > 0) {
    final sure = await confirm(
      context,
      title: 'Delete "${topic.name}"?',
      text:
          'Its ${cards(asked)} ${asked == 1 ? 'is' : 'are'} deleted with it. '
          'Its study sessions and past reviews stay.',
      action: 'Delete',
    );
    if (!sure) return (deleted: false, canUndo: false);
  }
  final now = count();
  container
      .read(reposProvider)
      .deleteTopicWithCards(
        topic.id,
        message: now == 0
            ? 'Deleted the topic "${topic.name}"'
            : 'Deleted the topic "${topic.name}" and its ${cards(now)}',
      );
  return (deleted: true, canUndo: now == 0);
}
