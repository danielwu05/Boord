import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/module.dart';
import 'settings_page.dart';

class SettingsModule extends FeatureModule {
  const SettingsModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'settings',
      title: 'Settings',
      icon: Icons.settings_outlined,
      builder: _build,
    ),
  ];

  static Widget _build(BuildContext context) => const SettingsPage();

  @override
  List<SearchHit> search(Ref ref, String query) => [
    for (final section in settingsSections)
      if ([
        section.title,
        ...section.words,
      ].any((text) => textMatches(text, query)))
        SearchHit(
          kind: 'Settings',
          title: section.title,
          pageId: 'settings',
          args: section.key,
        ),
  ];
}
