import 'package:flutter/widgets.dart';

import '../ui/ui.dart';
import 'page_top.dart';

/// Stands in for a page until its feature is built.
class UnbuiltPage extends StatelessWidget {
  const UnbuiltPage(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PageTop(title: title),
      const Empty('This page is not built yet.'),
    ],
  );
}
