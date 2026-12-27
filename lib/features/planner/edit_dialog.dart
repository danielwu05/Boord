import 'package:flutter/widgets.dart';

import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

const notSaved = 'This could not be saved. Your changes are still here.';

/// For a [what] that another device deleted while it was being edited.
String deletedMeanwhile(String what) =>
    'This $what was deleted, so it was not saved. What you typed is still here.';

/// Shows a form in a dialog. The form closes it with true when it is finished.
/// When it is closed otherwise while [isChanged], this asks before anything
/// typed is thrown away. The form reads its values from an object that outlives
/// the dialog, so "Keep editing" shows them again.
///
/// Opening another page closes all dialogs. The question then comes over that
/// page, so nothing here may depend on the first one.
Future<void> showEditDialog(
  BuildContext context, {
  required String title,
  required bool Function() isChanged,
  required WidgetBuilder builder,
}) async {
  final root = Navigator.of(context, rootNavigator: true);
  final done = watchUnsaved(context, isChanged);
  try {
    while (true) {
      final finished = await showBorrdDialog<bool>(
        root.context,
        title: title,
        builder: builder,
      );
      if ((finished ?? false) || !isChanged() || !root.mounted) return;
      final discard = await showBorrdDialog<bool>(
        root.context,
        title: 'Discard your changes?',
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            const Text('They are not saved yet.'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Btn(
                  'Keep editing',
                  primary: true,
                  onPressed: () => Navigator.pop(context, false),
                ),
                Btn('Discard', onPressed: () => Navigator.pop(context, true)),
              ],
            ),
          ],
        ),
      );
      if ((discard ?? false) || !root.mounted) return;
    }
  } finally {
    done();
  }
}

/// The end of a form: what is wrong, and its buttons.
class FormEnd extends StatelessWidget {
  const FormEnd({
    super.key,
    this.problem,
    required this.saveLabel,
    required this.onSave,
    this.onDelete,
  });

  final String? problem;
  final String saveLabel;
  final VoidCallback onSave;

  /// Null for a new item.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      if (problem != null)
        Semantics(
          liveRegion: true,
          child: Text(problem!, style: body(context, weight: FontWeight.w700)),
        ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn(saveLabel, primary: true, onPressed: onSave),
          if (onDelete != null) Btn('Delete', onPressed: onDelete),
        ],
      ),
    ],
  );
}
