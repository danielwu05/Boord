import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../shell/nav.dart';
import '../../shell/page_top.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'compare_block.dart';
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
    final drafts = ref.watch(gymDraftsProvider);
    final sessions = ref.watch(gymSessionsProvider);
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
        // Other drafts show on their day or session. A session that was
        // deleted meanwhile has no row left.
        for (final MapEntry(:key, value: draft) in drafts.entries)
          if (key.startsWith('session:') &&
              sessions.byId(key.substring('session:'.length)) == null)
            _Notice(
              text: key == 'session:'
                  ? 'You have a session that is not saved.'
                  : 'Your changes to a session are not saved.',
              onContinue: () =>
                  showSessionDialog(context, draft.base as GymSession?),
              onDiscard: () => ref.read(gymDraftsProvider.notifier).drop(key),
            ),
        const TwoCol(first: CompareBlock(), second: VolumeBlock()),
        const SizedBox(height: 16),
        ProgramBlock(editing: _editing),
      ],
    );
  }
}

/// Says below "Log session" that a session without a row is not saved.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    required this.onContinue,
    required this.onDiscard,
  });

  final String text;
  final VoidCallback onContinue, onDiscard;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Block(
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(liveRegion: true, child: Text(text, style: body(context))),
          Btn('Continue', small: true, onPressed: onContinue),
          Btn('Discard', small: true, onPressed: onDiscard),
        ],
      ),
    ),
  );
}
