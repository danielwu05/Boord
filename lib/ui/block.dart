import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import '../theme/tokens.dart';
import 'expandable_text.dart';
import 'framed.dart';
import 'list_row.dart';
import 'side_row.dart';

/// A card with an optional title. [trailing] sits at the end of the title line.
class Block extends StatelessWidget {
  const Block({super.key, this.title, this.trailing, required this.child});

  final String? title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final nested = context.findAncestorWidgetOfExactType<Block>() != null;
    final title = this.title;
    final hasHeader = title != null || trailing != null;
    return Framed(
      color: tokens.card,
      borderColor: tokens.line,
      borderWidth: tokens.borderWidth,
      radius: tokens.r3,
      shadow: nested ? const [] : blockShadow(tokens),
      // The title brings 7 px of its own, so that it is easy to tap.
      padding: EdgeInsets.fromLTRB(14, hasHeader ? 7 : 14, 14, 14),
      child: DefaultTextStyle(
        style: body(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasHeader)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: SideRow(
                  gap: 8,
                  minMain: minRowText(context),
                  main: title == null
                      ? const SizedBox()
                      : Semantics(
                          header: true,
                          child: ExpandableText(
                            title,
                            style: display(
                              context,
                              size: 16.8,
                              weight: FontWeight.w700,
                            ),
                            frame: (text) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: text,
                            ),
                          ),
                        ),
                  trailing: quietSide(context, trailing),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// The style's shadow for cards and card-like buttons.
List<BoxShadow> blockShadow(StyleTokens tokens) => switch (tokens.shadow) {
  ShadowKind.none => const [],
  ShadowKind.soft => const [
    BoxShadow(color: Color(0x0d000000), offset: Offset(0, 1), blurRadius: 2),
    BoxShadow(color: Color(0x12000000), offset: Offset(0, 6), blurRadius: 16),
  ],
  ShadowKind.hard => [BoxShadow(color: tokens.line, offset: Offset(4, 4))],
};
