import 'package:flutter/widgets.dart';

/// Text in a column of a list, such as the time before or the count after each
/// row. It takes the width of the widest of [among], the texts of every row, so
/// that what stands beside it starts at the same place on each of them.
class ColumnText extends StatelessWidget {
  const ColumnText(
    this.text, {
    super.key,
    required this.among,
    this.atEnd = false,
  });

  final String text;
  final Iterable<String> among;

  /// Whether the text is at the right of the column.
  final bool atEnd;

  static final _digit = RegExp('[0-9]');

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    // Digits are equally wide, so long lists have only a few different texts.
    final texts = {
      text,
      for (final other in among) other.replaceAll(_digit, '0'),
    };
    var width = 0.0;
    for (final text in texts) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      if (painter.width > width) width = painter.width;
      painter.dispose();
    }
    return SizedBox(
      width: width.ceilToDouble(),
      child: Text(text, textAlign: atEnd ? TextAlign.end : null),
    );
  }
}
