import 'package:flutter/widgets.dart';

import '../ui/ui.dart';

/// Runs [write], and says why when it could not be stored. Nothing was changed
/// then, so the page still shows how it was. Returns whether it worked.
bool tryWrite(BuildContext context, void Function() write) {
  try {
    write();
    return true;
  } catch (error) {
    showBorrdDialog<void>(
      context,
      title: 'Not saved',
      builder: (_) =>
          Text('borrd could not store this, so nothing was changed. $error'),
    );
    return false;
  }
}
