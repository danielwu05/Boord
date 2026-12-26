import 'package:flutter/widgets.dart';

import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

/// How an edit ended.
enum EditEnd { saved, deleted, closed }

const notSaved = 'This could not be saved. Your changes are still here.';

/// Shows a form in a dialog. When it is closed while [isChanged], it asks
/// before anything typed is thrown away. The form reads its values from an
/// object that outlives the dialog, so "Keep editing" shows them again.
Future<EditEnd> showEditDialog(
  BuildContext context, {
  required String title,
  required bool Function() isChanged,
  required WidgetBuilder builder,
}) async {
  while (true) {
    if (!context.mounted) break;
    final end = await showBorrdDialog<EditEnd>(
      context,
      title: title,
      builder: builder,
    );
    if (end != null) return end;
    if (!isChanged() || !context.mounted) break;
    final discard = await showBorrdDialog<bool>(
      context,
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
    if (discard ?? false) break;
  }
  return EditEnd.closed;
}

/// The end of a form: what is wrong, and its buttons.
class FormEnd extends StatelessWidget {
  const FormEnd({
    super.key,
    this.problem,
    required this.saveLabel,
    required this.onSave,
    this.canDelete = false,
  });

  final String? problem;
  final String saveLabel;
  final VoidCallback onSave;
  final bool canDelete;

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
          if (canDelete)
            Btn(
              'Delete',
              onPressed: () => Navigator.pop(context, EditEnd.deleted),
            ),
        ],
      ),
    ],
  );
}
