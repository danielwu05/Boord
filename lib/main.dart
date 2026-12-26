import 'package:flutter/material.dart';

import 'theme/borrd_theme.dart';
import 'theme/styles.dart';
import 'ui/logo.dart';

void main() => runApp(const BorrdApp());

class BorrdApp extends StatelessWidget {
  const BorrdApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'borrd',
    debugShowCheckedModeBanner: false,
    builder: (context, child) => BorrdTheme(
      tokens: resolveStyle(
        id: StyleId.classic,
        brightness: MediaQuery.platformBrightnessOf(context),
      ),
      child: child!,
    ),
    home: const _StartPage(),
  );
}

class _StartPage extends StatelessWidget {
  const _StartPage();

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const Key('page'),
    color: BorrdTheme.of(context).background,
    child: Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const BorrdLogo(),
          Text(
            'borrd',
            style: display(context, size: 30, weight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}
