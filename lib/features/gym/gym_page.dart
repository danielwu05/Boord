import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'compare_block.dart';
import 'day_dialog.dart';
import 'gym_data.dart';
import 'gym_state.dart';
import 'program_block.dart';
import 'session_dialog.dart';
import 'volume_block.dart';

class GymPage extends ConsumerStatefulWidget {
  const GymPage({super.key});

  @override
  ConsumerState<GymPage> createState() => _GymPageState();
}

class _GymPageState extends ConsumerState<GymPage> {
  bool _editing = false;
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    final session = argsOf<GymSession>(context);
    if (session == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showSessionDialog(context, session);
    });
  }

  @override
  Widget build(BuildContext context) {
    final undo = ref.watch(gymUndoProvider);
    final drafts = ref.watch(gymDraftsProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTop(
          title: 'Gym',
          actions: [
            Btn(
              _editing ? 'Done' : 'Edit program',
              primary: _editing,
              onPressed: () => setState(() => _editing = !_editing),
            ),
            Btn(
              'Log session',
              icon: Icons.add,
              primary: true,
              onPressed: () => showSessionDialog(context),
            ),
          ],
        ),
        if (undo != null)
          _Notice(
            text: undo.text,
            action: 'Undo',
            onAction: () {
              undo.undo();
              ref.read(gymUndoProvider.notifier).clear();
            },
            dismiss: 'Dismiss',
            onDismiss: () => ref.read(gymUndoProvider.notifier).clear(),
          ),
        for (final MapEntry(:key, value: draft) in drafts.entries)
          _Notice(
            text: _draftText(key),
            action: 'Continue',
            onAction: () => key.startsWith('day:')
                ? showDayDialog(context, int.parse(key.substring(4)))
                : showSessionDialog(context, draft.base as GymSession?),
            dismiss: 'Discard',
            onDismiss: () => ref.read(gymDraftsProvider.notifier).drop(key),
          ),
        const TwoCol(first: CompareBlock(), second: VolumeBlock()),
        const SizedBox(height: 16),
        ProgramBlock(editing: _editing),
      ],
    );
  }

  String _draftText(String key) {
    if (key.startsWith('day:')) {
      final day = weekdayNames[int.parse(key.substring(4))];
      return 'Your changes to the $day workout are not saved.';
    }
    return key == 'session:'
        ? 'You have a session that is not saved.'
        : 'Your changes to a session are not saved.';
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.action,
    required this.onAction,
    required this.dismiss,
    required this.onDismiss,
  });

  final String text, action, dismiss;
  final VoidCallback onAction, onDismiss;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Block(
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(text, style: body(context)),
          ),
          Btn(action, small: true, onPressed: onAction),
          Btn(dismiss, small: true, onPressed: onDismiss),
        ],
      ),
    ),
  );
}
