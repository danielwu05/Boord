import 'package:flutter/widgets.dart';

import '../ui/ui.dart';

/// Asks before something that is hard to undo. True only when the user pressed
/// [action].
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showBorrdDialog<bool>(
      context,
      title: title,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(text),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                action,
                primary: true,
                onPressed: () => Navigator.pop(context, true),
              ),
              Btn('Cancel', onPressed: () => Navigator.pop(context, false)),
            ],
          ),
        ],
      ),
    ) ??
    false;
