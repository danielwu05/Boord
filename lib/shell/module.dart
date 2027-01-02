import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';

export 'text_match.dart' show textMatches;

/// The groups of the sidebar and the More sheet, in order.
enum NavGroup {
  plan('Plan'),
  study('Study'),
  life('Life');

  const NavGroup(this.title);

  final String title;
}

/// How much of a page's width a block takes: one column, two, or all of them.
enum BlockSize {
  small('S'),
  medium('M'),
  large('L');

  const BlockSize(this.code);

  /// How `PageLayout.sizes` stores it.
  final String code;

  static BlockSize? fromCode(String? code) {
    for (final size in values) {
      if (size.code == code) return size;
    }
    return null;
  }
}

/// A page of the app: either [blocks] that the user can arrange, or a page of
/// its own made by [builder].
///
/// Both start with a `PageTop`, which holds the title and the page's actions.
class PageDef {
  const PageDef({
    required this.id,
    required this.title,
    required this.icon,
    this.group,
    this.builder,
    this.blocks = const [],
    this.header,
    this.editable = true,
    this.scrolls = true,
    this.inNavigation = true,
    this.private = false,
  });

  /// Never changes, since settings and layouts refer to it.
  final String id;

  final String title;
  final IconData icon;

  /// Null puts the page beside the groups instead of in one.
  final NavGroup? group;

  /// Makes the whole page. Leave it null for a page of [blocks].
  final WidgetBuilder? builder;

  final List<BlockDef> blocks;

  /// Makes the top of a page of [blocks]. Without it that is a `PageTop` with
  /// [title].
  final WidgetBuilder? header;

  /// Whether the user can move, resize and hide the [blocks].
  final bool editable;

  /// The shell scrolls what [builder] makes. Set this to false for a page that
  /// scrolls by itself, such as one with a long lazy list. It then gets all the
  /// height, and should leave `pageEnd` free below its content.
  final bool scrolls;

  /// False for a page that is only opened from other pages and from search.
  final bool inNavigation;

  /// Hidden while `privateHiddenProvider` is true.
  final bool private;
}

/// A block on a page or on Today.
class BlockDef {
  const BlockDef({
    required this.key,
    required this.title,
    required this.builder,
    this.defaultSize = BlockSize.small,
    this.startsHidden = false,
    this.private = false,
  });

  /// Unique on its page, and never changes, since layouts refer to it.
  final String key;

  /// The name used while editing the layout.
  final String title;

  /// Makes the whole block, normally a `Block` with a title of its own. It must
  /// not scroll vertically.
  final WidgetBuilder builder;

  final BlockSize defaultSize;

  /// Whether the user has to add the block to see it.
  final bool startsHidden;

  /// Hidden while `privateHiddenProvider` is true.
  final bool private;
}

/// Something that search found.
class SearchHit {
  const SearchHit({
    required this.kind,
    required this.title,
    required String this.pageId,
    this.sub,
    this.args,
    this.private = false,
  }) : onOpen = null;

  /// Something to do rather than something to look at. Search also offers it
  /// before anything is typed.
  const SearchHit.action({
    required this.title,
    required String this.pageId,
    this.sub,
    this.args,
    this.private = false,
  }) : kind = actions,
       onOpen = null;

  /// Runs [onOpen], after search has closed, instead of opening a page.
  const SearchHit.run({
    required this.kind,
    required this.title,
    required void Function(BuildContext context) this.onOpen,
    this.sub,
    this.private = false,
  }) : pageId = null,
       args = null;

  static const actions = 'Actions';

  /// The heading it is listed under, such as `Topics`.
  final String kind;

  final String title;
  final String? sub;

  /// Where it leads, as in `goTo`.
  final String? pageId;
  final Object? args;
  final void Function(BuildContext context)? onOpen;

  /// Hidden while `privateHiddenProvider` is true.
  final bool private;
}

/// When the reminder of an event that lasts whole days comes.
const allDayHour = 9;

/// What a reminder is about. The user can turn each off but [timer] and
/// [updates], which the settings of updates turn off.
enum NoticeKind {
  reviews('Reviews due'),
  events('An event starts soon'),
  exams('An exam is coming'),
  habits('Habits'),
  diary('Diary'),
  timer('Focus timer'),
  updates('borrd can be updated'),
  mail('New mail');

  const NoticeKind(this.title);

  /// What to call it where nothing private may be shown.
  final String title;
}

/// A reminder, shown behind the bell and as a notification of the system.
class Notice {
  const Notice({
    required this.id,
    required this.kind,
    required this.title,
    required this.text,
    required this.at,
    required this.until,
    required this.pageId,
    this.args,
    this.private = false,
  });

  /// The same for the same reminder, and with the day in it.
  final String id;
  final NoticeKind kind;
  final String title, text;

  /// When to remind, and when that no longer helps.
  final DateTime at, until;

  /// Where it leads, as in `goTo`.
  final String pageId;
  final Object? args;

  /// Hidden while `privateHiddenProvider` is true.
  final bool private;
}

/// What a feature adds to the app.
abstract class FeatureModule {
  const FeatureModule();

  List<PageDef> get pages => const [];

  /// Blocks for the Today page.
  List<BlockDef> get todayBlocks => const [];

  /// What [query] finds, best first; use `textMatches` to compare. The query is
  /// trimmed. When it is empty only [SearchHit.actions] are shown.
  ///
  /// Use `ref.watch`, so that results stay current.
  List<SearchHit> search(Ref ref, String query) => const [];

  /// What to remind the user of on [day], which is today or one of the next
  /// days. Use `ref.watch`.
  List<Notice> notices(Ref ref, Day day) => const [];

  /// Runs when the app opens, when it comes back, and every 10 minutes while it
  /// is open, for work that is due by then. It must not take long or throw.
  void wake(WidgetRef ref) {}

  /// Runs when the user leaves the app. As quick as [wake].
  void leave(WidgetRef ref) {}

  /// The number on the page's navigation button; 0 shows none. Use `ref.watch`.
  int badge(Ref ref, String pageId) => 0;
}
