import 'dart:math';

import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'btn.dart';
import 'list_row.dart';
import 'screen_size.dart';
import 'side_row.dart';

/// Opens a dialog: a sheet at the bottom on phones, centred on anything wider.
/// Its content scrolls when it is too long. Closing it without a choice
/// returns null.
Future<T?> showBorrdDialog<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close',
  barrierColor: const Color(0x730b1f4b),
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 150),
  pageBuilder: (context, _, _) => _Dialog(title: title, builder: builder),
);

class _Dialog extends StatelessWidget {
  const _Dialog({required this.title, required this.builder});

  final String title;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final media = MediaQuery.of(context);
    final sheet = ScreenSize.of(context) == ScreenSize.phone;
    final height = media.size.height - media.viewInsets.bottom;
    final edge = BorderSide(
      color: tokens.ink,
      width: max(1, tokens.borderWidth),
    );
    final corner = Radius.circular(tokens.r3);
    final space = (media.size.width * 0.03).clamp(14.0, 28.0);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Align(
        alignment: sheet ? Alignment.bottomCenter : Alignment.center,
        child: Container(
          key: const Key('dialog'),
          width: sheet ? double.infinity : min(660, media.size.width * 0.92),
          constraints: BoxConstraints(maxHeight: height * (sheet ? 0.9 : 0.88)),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: tokens.card,
            border: sheet ? Border(top: edge) : Border.fromBorderSide(edge),
            borderRadius: sheet
                ? BorderRadius.vertical(top: corner)
                : BorderRadius.all(corner),
          ),
          child: SingleChildScrollView(
            padding:
                EdgeInsets.all(space) +
                EdgeInsets.only(bottom: sheet ? media.padding.bottom : 0),
            child: DefaultTextStyle(
              style: body(context),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  SideRow(
                    gap: 16,
                    runGap: 10,
                    minMain: minRowText(context),
                    main: Semantics(
                      header: true,
                      namesRoute: true,
                      child: Text(
                        title,
                        style: display(
                          context,
                          size: 21.6,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    trailing: Btn(
                      'Close',
                      small: true,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  Builder(builder: builder),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
