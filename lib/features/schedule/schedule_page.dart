import 'dart:math';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/page_top.dart';
import '../../shell/tags.dart';
import '../../shell/typing.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'block_dialogs.dart';
import 'placement_block.dart';
import 'schedule_edits.dart';
import 'schedule_text.dart';
import 'week_grid.dart';

class SchedulePage extends ConsumerStatefulWidget {
  const SchedulePage({super.key});

  @override
  ConsumerState<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends ConsumerState<SchedulePage> {
  late final ScheduleEdits _edits;
  bool _editing = false, _copies = false, _removing = false;

  /// The day that phones show.
  late int _day = ref.read(todayProvider).weekday;

  /// What the last edit did.
  String? _status;

  /// Whether the user can reach the page: no dialog or lock is above it.
  bool _reachable = true;

  @override
  void initState() {
    super.initState();
    _edits = ScheduleEdits(ref.read(reposProvider));
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reachable =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Ctrl+Z, Ctrl+Shift+Z and Ctrl+Y, wherever the focus is on the page.
  bool _onKey(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (!_editing ||
        event is KeyUpEvent ||
        !(keys.isControlPressed || keys.isMetaPressed) ||
        keys.isAltPressed ||
        !_reachable ||
        isTyping()) {
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyY) {
      _redo();
    } else if (event.logicalKey == LogicalKeyboardKey.keyZ) {
      keys.isShiftPressed ? _redo() : _undo();
    } else {
      return false;
    }
    return true;
  }

  /// Kept, because a dialog can close after the page is gone.
  bool _time24 = true;

  String _at(ScheduleBlock block) =>
      '${shortWeekday(block.day)} ${hourText(block.hour, time24: _time24)}';

  /// Stores one edit, and says what it did. Returns the blocks as stored.
  /// Throws when it could not be stored.
  List<ScheduleBlock?> _store(String message, List<BlockChange> changes) {
    final done = _edits.apply(message, changes);
    if (done.isEmpty || !mounted) return done;
    setState(() {
      if (done.first case final first?) _day = first.day;
      final blocks = _edits.blocks;
      _status = [
        '$message.',
        for (final block in done.nonNulls)
          ?overlapText(block, overlapping(block, blocks)),
      ].join(' ');
    });
    return done;
  }

  /// Runs [change], and says [problem] when it could not be stored.
  void _try(VoidCallback change, [String problem = 'be saved']) {
    try {
      change();
    } catch (e) {
      setState(() => _status = 'This could not $problem. $e');
    }
  }

  void _undo() => _try(() {
    final undone = _edits.undo();
    if (undone != null) setState(() => _status = 'Undone: $undone.');
  }, 'be undone');

  void _redo() => _try(() {
    final redone = _edits.redo();
    if (redone != null) setState(() => _status = 'Done again: $redone.');
  }, 'be done again');

  void _remove(ScheduleBlock block) => _store(
    'Removed "${blockName(block)}" from the schedule',
    [(before: block, after: null)],
  );

  void _drop(ScheduleBlock from, ScheduleBlock to, {required bool copy}) =>
      _try(
        () => copy
            ? _store('Copied "${blockName(from)}" to ${_at(to)}', [
                (before: null, after: copyOf(to)),
              ])
            : _store('Moved "${blockName(from)}" to ${_at(to)}', [
                (before: from, after: to),
              ]),
      );

  void _add(int day, int hour) =>
      _edit(ScheduleBlock(id: '', name: '', day: day, hour: hour));

  Future<void> _tap(ScheduleBlock block) async {
    if (_editing) {
      return _removing ? _try(() => _remove(block)) : await _edit(block);
    }
    if (await showBlock(context, block, time24: _time24) && mounted) {
      setState(() => _editing = true);
      await _edit(block);
    }
  }

  Future<void> _edit(ScheduleBlock block) async {
    ScheduleBlock? added;
    await editBlock(
      context,
      block,
      store: (edited, action) => added = _finish(block, edited, action),
    );
    // To choose where the copy goes.
    if (added case final copy? when mounted) await _edit(copy);
  }

  /// Does what was chosen in the editor. Returns the copy when that was to
  /// duplicate the block.
  ScheduleBlock? _finish(
    ScheduleBlock block,
    ScheduleBlock edited,
    BlockAction action,
  ) {
    final name = blockName(edited);
    final isNew = block.id.isEmpty;
    final BlockChange change = (before: isNew ? null : block, after: edited);
    switch (action) {
      case BlockAction.keep:
        _store(
          isNew
              ? 'Added "$name" on ${_at(edited)}'
              : 'Changed "$name" in the schedule',
          [change],
        );
      case BlockAction.delete:
        _remove(block);
      case BlockAction.weekdays:
        final copies = weekdayCopies(edited, _edits.blocks);
        _store('Copied "$name" to every weekday', [
          change,
          for (final copy in copies) (before: null, after: copy),
        ]);
        if (copies.isEmpty && mounted) {
          setState(() => _status = '"$name" is already on every weekday.');
        }
      case BlockAction.duplicate:
        final after = edited.hour + edited.length;
        final copy = copyOf(edited).copyWith(
          hour: after + edited.length <= lastHour ? after : edited.hour,
        );
        return _store('Duplicated "$name"', [
          (before: null, after: copy),
          change,
        ]).first;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = ref.watch(scheduleBlocksProvider);
    final (weekStart, time24) = ref.watch(
      settingsProvider.select((s) => (s.weekStart.weekday, s.time24)),
    );
    _time24 = time24;
    final phone = ScreenSize.of(context) == ScreenSize.phone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTop(title: 'Schedule'),
        Block(
          title: 'Week',
          trailing: Btn(
            _editing ? 'Done' : 'Edit',
            small: true,
            primary: _editing,
            onPressed: () => setState(() {
              _editing = !_editing;
              _removing = false;
              _status = null;
            }),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (_editing) _toolbar(phone),
              if (blocks.isEmpty)
                Empty(
                  _editing
                      ? 'Nothing here yet. Add your first block.'
                      : 'Nothing here yet. Press Edit to add classes, study '
                            'time and other weekly blocks.',
                )
              else
                Padding(
                  padding: EdgeInsets.only(bottom: phone ? 0 : 10),
                  child: _Hours(blocks),
                ),
              if (phone)
                _dayList(blocks, weekStart, time24)
              else
                WeekGrid(
                  blocks: blocks,
                  weekStart: weekStart,
                  today: ref.watch(todayProvider).weekday,
                  time24: time24,
                  copies: _copies,
                  onTap: _tap,
                  onAdd: _editing && !_removing ? _add : null,
                  onDrop: _editing && !_removing ? _drop : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const PlacementBlock(),
      ],
    );
  }

  Widget _toolbar(bool phone) {
    final tokens = BorrdTheme.of(context);
    final quiet = body(context, size: 13.6, color: tokens.mute);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!phone)
              JoinSegments(
                child: Seg<bool>(
                  options: const [(false, 'Drag moves'), (true, 'Drag copies')],
                  value: _copies,
                  onChanged: (on) => setState(() => _copies = on),
                ),
              ),
            Btn(
              'Block',
              icon: Icons.add,
              primary: true,
              onPressed: _removing ? null : () => _add(_day, 12),
            ),
            IconBtn(
              Icons.delete_outline,
              label: _removing ? 'Stop removing blocks' : 'Remove blocks',
              primary: _removing,
              onPressed: () => setState(() => _removing = !_removing),
            ),
            IconBtn(
              Icons.undo,
              label: 'Undo',
              onPressed: _edits.canUndo ? _undo : null,
            ),
            IconBtn(
              Icons.redo,
              label: 'Redo',
              onPressed: _edits.canRedo ? _redo : null,
            ),
          ],
        ),
        Text(
          _removing
              ? 'Tap a block to remove it · Undo brings it back'
              : phone
              ? 'Tap a block to change, move or duplicate it'
              : 'Drag a block to another time (hold Alt to copy) · tap one to '
                    'change it · tap an empty slot to add one',
          style: quiet,
        ),
        if (_status case final status?)
          Semantics(
            liveRegion: true,
            child: Text(status, style: body(context, size: 14.4)),
          ),
      ],
    );
  }

  Widget _dayList(List<ScheduleBlock> blocks, int weekStart, bool time24) {
    final shown = blocks.where((b) => b.day == _day).toList();
    final tags = ref.watch(tagsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg<int>(
          options: [
            for (var i = 0; i < 7; i++)
              ((weekStart + i) % 7, shortWeekday((weekStart + i) % 7)),
          ],
          value: _day,
          even: true,
          onChanged: (day) => setState(() => _day = day),
        ),
        const SizedBox(height: 8),
        for (final block in shown)
          ListRow(
            key: ValueKey(block.id),
            leading: ColumnText(
              blockTime(block, time24: time24),
              among: [
                for (final other in shown) blockTime(other, time24: time24),
              ],
            ),
            text: blockName(block),
            trailing: blockFacts(block, tags).isEmpty
                ? null
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OpensInFull(
                        child: TagChips(ids: block.tags, tags: tags),
                      ),
                      if (block.reviews == BlockReviews.window)
                        ChipLabel(
                          'Review window',
                          dotColor: BorrdTheme.of(context).accent,
                        ),
                    ],
                  ),
            onTap: () => _tap(block),
          ),
        if (shown.isEmpty) Empty('Nothing on ${longWeekday(_day)} yet.'),
      ],
    );
  }
}

/// Hours a week: in total, for each tag in use, and set aside for reviews.
class _Hours extends ConsumerWidget {
  const _Hours(this.blocks);

  final List<ScheduleBlock> blocks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int hours(bool Function(ScheduleBlock block) counts) =>
        blocks.where(counts).fold(0, (sum, block) => sum + block.length);
    final numbers = [
      (hours((_) => true), 'in total'),
      for (final tag in ref.watch(tagsProvider))
        if (hours((b) => b.tags.contains(tag.id)) case final n when n > 0)
          (n, tag.name),
      if (hours((b) => b.reviews == BlockReviews.window) case final n
          when n > 0)
        (n, 'for reviews'),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final least = MediaQuery.textScalerOf(context).scale(104);
        final fit = max(1, box.maxWidth ~/ least);
        // One line where there is room. Otherwise lines of about the same
        // length, so that no number is left alone below a full line.
        final lines = (numbers.length / fit).ceil();
        final columns = (numbers.length / lines).ceil();
        // As wide as their text rather than spread over the page, where they
        // would look like they belong to the days below.
        return Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              for (var i = 0; i < numbers.length; i += columns)
                TableRow(
                  children: [
                    for (var j = i; j < i + columns; j++)
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: j == i + columns - 1 ? 0 : 28,
                          top: i == 0 ? 0 : 8,
                        ),
                        child: j < numbers.length
                            ? ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: least * 1.5,
                                ),
                                child: BigNumber(
                                  value: '${full(numbers[j].$1)} h',
                                  label: numbers[j].$2,
                                ),
                              )
                            : const SizedBox(),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
