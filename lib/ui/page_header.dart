import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'screen_size.dart';
import 'seg.dart';
import 'side_row.dart';

/// The top of a page: a line of context, the title, and the page's actions
/// beside it or, where there is no room, below it.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.sub,
    this.actions = const [],
    this.actionsAtEnd = false,
  });

  final String title;
  final String? sub;
  final List<Widget> actions;

  /// Whether the actions are at the right when they are below the title too.
  final bool actionsAtEnd;

  @override
  Widget build(BuildContext context) {
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    // In wide windows the actions are level with the top line, as the search
    // button beside them is.
    final besideSub = sub != null && !ScreenSize.of(context).isNarrow;
    final line = sub == null
        ? null
        : Text(
            sub!,
            style: body(
              context,
              size: 14.4,
              color: BorrdTheme.of(context).mute,
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          if (!besideSub) ?line,
          // As high as a button, so that titles are at the same place on pages
          // with and without one.
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: phone ? 0 : 44),
            child: SideRow(
              gap: 16,
              runGap: 10,
              minMain: 260,
              strict: true,
              runAtEnd: actionsAtEnd,
              atTop: besideSub,
              main: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (besideSub) ?line,
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: display(
                        context,
                        size: phone ? 24 : 30.4,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              trailing: actions.isEmpty
                  ? null
                  : JoinSegments(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: actionsAtEnd
                            ? WrapAlignment.end
                            : WrapAlignment.start,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: actions,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
