import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/borrd_theme.dart';
import '../ui/ui.dart' hide TextInput;
import 'block_page.dart';
import 'module.dart';
import 'nav.dart';
import 'nav_sections.dart';
import 'registry.dart';
import 'notices.dart';
import 'notices_dialog.dart';
import 'page_top.dart';
import 'quick_capture.dart';
import 'search.dart';
import 'sidebar.dart';
import 'tabs_bar.dart';
import 'typing.dart';
import 'undo.dart';

/// The app's frame: the navigation, the page that is open, and the buttons for
/// search and quick capture that float over it.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  /// Badges and pages may need the review queue, which takes a moment to build
  /// with a long history, so the first frame goes without them.
  bool _started = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _started = true);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Not above a dialog, which may hold text that is not saved: the result would
  /// close it.
  bool _search() {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    openSearch(context);
    return true;
  }

  /// Not a Shortcuts widget, since those only work while something below them
  /// has focus. Turning off the shell's TickerMode, as something that covers it
  /// should, turns these off too.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    final keys = HardwareKeyboard.instance;
    final command = keys.isControlPressed || keys.isMetaPressed;
    if (command &&
        !keys.isAltPressed &&
        !keys.isShiftPressed &&
        event.logicalKey == LogicalKeyboardKey.keyK) {
      return _search();
    }
    return !command && event.character == '/' && !isTyping() && _search();
  }

  /// Dialogs are routes above this one, so the system closes those first.
  void _back() {
    if (ref.read(backStepsProvider).take()) return;
    final start = ref.read(startPageProvider);
    if (ref.read(currentPageProvider).id != start.id) {
      ref.read(navProvider.notifier).go(start.id);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final narrow = ScreenSize.of(context).isNarrow;
    final sidebar = !narrow && !ref.watch(sidebarHiddenProvider);
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final tabs = narrow && keyboard == 0;
    final visit = ref.watch(navProvider);

    final area = MediaQuery.removePadding(
      context: context,
      removeLeft: sidebar,
      removeBottom: tabs || keyboard > 0,
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: Stack(
          children: [
            if (_started)
              Positioned.fill(
                // The same page keeps its state when the window is resized.
                child: PageHost(
                  key: GlobalObjectKey(visit),
                  visit: visit,
                  showBrand: !sidebar,
                ),
              ),
            _Floating(
              narrow: narrow,
              showBrand: !sidebar,
              showCapture: keyboard == 0,
              onSearch: _search,
            ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (sidebar)
                      _TabPart(1, child: Sidebar(showBadges: _started)),
                    Expanded(child: area),
                  ],
                ),
              ),
              if (tabs) _TabPart(5, child: TabsBar(showBadges: _started)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A part of the window that Tab goes through before it enters the next one, in
/// the order of [place].
class _TabPart extends StatelessWidget {
  const _TabPart(this.place, {required this.child});

  final double place;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalOrder(
    order: NumericFocusOrder(place),
    child: FocusTraversalGroup(child: child),
  );
}

/// Between a page and the edges of the window.
double _pageMargin(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * 0.025).clamp(14.0, 32.0);

/// Between a page's content and the sides of the area it is shown in, which is
/// [width] wide. Very wide windows keep the content in the middle.
double _pageSide(BuildContext context, double width) =>
    max(_pageMargin(context), (width - 1600) / 2);

const _brandHeight = 48.0;

/// One page as the shell shows it: with its margins and scrolling, and with the
/// brand above it where there is no sidebar. The Undo bar floats over it.
class PageHost extends ConsumerWidget {
  const PageHost({super.key, required this.visit, this.showBrand = false});

  final Visit visit;
  final bool showBrand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PageDef page =
        ref.watch(pageProvider(visit.page)) ?? ref.watch(startPageProvider);
    final insets = MediaQuery.paddingOf(context);
    final margin = _pageMargin(context);
    final builder = page.builder;
    final content = VisitScope(
      visit: page.id == visit.page ? visit : Visit(page.id),
      child: KeyedSubtree(
        key: const ValueKey('page'),
        child: builder == null
            ? BlockPage(page, key: ValueKey(page.id))
            : Builder(key: ValueKey(page.id), builder: builder),
      ),
    );
    final brand = showBrand
        ? Container(
            constraints: const BoxConstraints(minHeight: _brandHeight),
            // Beside the buttons that float there.
            padding: EdgeInsets.only(
              right: ScreenSize.of(context).isNarrow ? 96 : 112,
            ),
            margin: const EdgeInsets.only(bottom: 16),
            child: Row(
              spacing: 8,
              children: [
                const Flexible(child: Brand()),
                if (!ScreenSize.of(context).isNarrow) const SidebarButton(),
              ],
            ),
          )
        : null;

    final layout = LayoutBuilder(
      builder: (context, box) {
        final side = _pageSide(context, box.maxWidth);
        final around = EdgeInsets.fromLTRB(
          side + insets.left,
          margin + insets.top + (showBrand ? 0 : 6),
          side + insets.right,
          0,
        );
        // The margins above already keep clear of the system's bars.
        return MediaQuery.removePadding(
          context: context,
          removeLeft: true,
          removeTop: true,
          removeRight: true,
          child: page.scrolls || builder == null
              ? SingleChildScrollView(
                  primary: true,
                  padding: around.copyWith(
                    bottom: margin + pageEnd + insets.bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [?brand, content],
                  ),
                )
              : Padding(
                  padding: around,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?brand,
                      Expanded(key: const ValueKey('rest'), child: content),
                    ],
                  ),
                ),
        );
      },
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _TabPart(2, child: layout),
        // The page scrolls below the system's clock and icons, which have no
        // background of their own.
        if (insets.top > 0)
          Align(
            alignment: Alignment.topCenter,
            child: IgnorePointer(
              child: ColoredBox(
                key: const Key('behind status bar'),
                color: BorrdTheme.of(context).background,
                child: SizedBox(width: double.infinity, height: insets.top),
              ),
            ),
          ),
        const _TabPart(3, child: UndoHost()),
      ],
    );
  }
}

/// The round buttons over the page. They stay in place while it scrolls.
class _Floating extends StatelessWidget {
  const _Floating({
    required this.narrow,
    required this.showBrand,
    required this.showCapture,
    required this.onSearch,
  });

  final bool narrow, showBrand, showCapture;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final margin = _pageMargin(context);
    final size = narrow ? 44.0 : 48.0;
    // Level with the brand, or with the page's title where that is on top.
    final middle = showBrand ? margin + _brandHeight / 2 : margin + 6 + 44 / 2;
    return Positioned.fill(
      child: _TabPart(
        4,
        child: LayoutBuilder(
          builder: (context, box) {
            // In line with the right edge of the page's blocks.
            final right = _pageSide(context, box.maxWidth) + insets.right;
            return Stack(
              children: [
                Positioned(
                  top: middle - size / 2 + insets.top,
                  right: right,
                  child: _RoundButton(
                    Icons.search,
                    label: 'Search',
                    size: size,
                    onTap: onSearch,
                  ),
                ),
                Positioned(
                  top: middle - size / 2 + insets.top,
                  right: right + size + 8,
                  child: _Bell(size: size),
                ),
                if (showCapture)
                  Positioned(
                    bottom: 14 + insets.bottom,
                    right: right,
                    child: _RoundButton(
                      Icons.add,
                      label: 'Quick capture',
                      size: size,
                      primary: true,
                      onTap: () => openQuickCapture(context),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Opens the reminders, and says how many there are.
class _Bell extends ConsumerWidget {
  const _Bell({required this.size});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(currentNoticesProvider).length;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _RoundButton(
          Icons.notifications_none,
          label: count == 0 ? 'Notifications' : 'Notifications, $count new',
          size: size,
          onTap: () => openNotices(context),
        ),
        if (count > 0)
          Positioned(
            top: -4,
            right: -4,
            child: IgnorePointer(
              child: ExcludeSemantics(child: CountBadge(count)),
            ),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
    this.icon, {
    required this.label,
    required this.size,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    return Pressable(
      onTap: onTap,
      label: label,
      minSize: size,
      radius: size / 2,
      builder: (context, active) => Framed(
        color: primary
            ? Color.lerp(tokens.accent, tokens.ink, active ? 0.15 : 0)
            : (active ? tokens.fill2 : tokens.card),
        borderColor: primary ? tokens.accent : tokens.ink,
        borderWidth: 1.5,
        radius: size / 2,
        shadow: const [
          BoxShadow(
            color: Color(0x260b1f4b),
            offset: Offset(0, 2),
            blurRadius: 10,
          ),
        ],
        child: SizedBox.square(
          dimension: size - 3,
          child: Icon(
            icon,
            size: primary ? 26 : 22,
            color: primary ? tokens.onAccent : tokens.ink,
          ),
        ),
      ),
    );
  }
}
