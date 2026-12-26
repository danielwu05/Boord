import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'gym_state.dart';

/// Stands next to what opens a dialog while its input is not saved.
class DraftNotice extends ConsumerWidget {
  const DraftNotice({
    super.key,
    required this.draftKey,
    required this.onContinue,
  });

  final String draftKey;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Not saved.',
            style: body(context, weight: FontWeight.w700),
          ),
        ),
        Btn('Continue', small: true, onPressed: onContinue),
        Btn(
          'Discard',
          small: true,
          onPressed: () => ref.read(gymDraftsProvider.notifier).drop(draftKey),
        ),
      ],
    ),
  );
}
