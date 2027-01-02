import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/borrd_theme.dart';
import 'expandable_text.dart';
import 'pressable.dart';
import 'side_row.dart';

/// One line of a list, with a thin line above it unless it is the first child
/// of its [Column].
///
/// Long text is cut and opens on tap. When the row itself has an [onTap], the
/// text wraps instead, but cut text in [trailing], such as a long chip, no
/// longer opens by itself: where the row leads must show it in full. Wrap it in
/// `OpensInFull` to say so. A `ProgressBar` in [trailing] needs a width.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    this.leading,
    required this.text,
    this.sub,
    this.trailing,
    this.onTap,
  });

  final Widget? leading, trailing;
  final String text;
  final String? sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    Widget padded(Widget text) => Padding(
      padding: EdgeInsets.only(top: 8, bottom: sub == null ? 8 : 0),
      child: text,
    );
    return RowLine(
      color: tokens.line,
      child: Pressable(
        onTap: onTap,
        button: onTap != null,
        radius: tokens.r1,
        builder: (context, active) => ColoredBox(
          color: active ? tokens.fill : const Color(0x00000000),
          child: SideRow(
            minMain: minRowText(context),
            runEnd: 8,
            leading: quietSide(context, leading),
            main: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (onTap == null)
                  ExpandableText(text, style: body(context), frame: padded)
                else
                  padded(Text(text, style: body(context))),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      sub!,
                      style: body(context, size: 13.6, color: tokens.mute),
                    ),
                  ),
              ],
            ),
            trailing: quietSide(context, trailing),
          ),
        ),
      ),
    );
  }
}

/// Small, muted text for what stands beside the main text of a row or title. Its
/// digits are equally wide, so that they line up from row to row.
Widget? quietSide(BuildContext context, Widget? child) => child == null
    ? null
    : DefaultTextStyle(
        style: body(
          context,
          size: 13.6,
          color: BorrdTheme.of(context).mute,
        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        child: child,
      );

/// The least width the main text of a row keeps before the rest moves below
/// it: 11 em with enlarged text, as in the wireframe, and less otherwise,
/// because the text can then be cut.
double minRowText(BuildContext context) {
  final em = MediaQuery.textScalerOf(context).scale(16);
  return em * (em > 16 ? 11 : 6);
}

/// Draws the line above a row.
class RowLine extends SingleChildRenderObjectWidget {
  const RowLine({super.key, required this.color, required super.child});

  final Color color;

  @override
  RenderRowLine createRenderObject(BuildContext context) =>
      RenderRowLine(color);

  @override
  void updateRenderObject(BuildContext context, RenderRowLine renderObject) =>
      renderObject.color = color;
}

class RenderRowLine extends RenderProxyBox {
  RenderRowLine(this._color);

  Color _color;
  set color(Color color) {
    if (color == _color) return;
    _color = color;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final place = parentData;
    final isFirst =
        place is ContainerBoxParentData && place.previousSibling == null;
    if (!isFirst) {
      context.canvas.drawRect(
        offset & Size(size.width, 1),
        Paint()..color = _color,
      );
    }
  }
}
