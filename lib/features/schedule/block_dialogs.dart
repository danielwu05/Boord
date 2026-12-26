import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'schedule_edits.dart';
import 'schedule_text.dart';

/// What to do with the block besides keeping the edits.
enum BlockAction { keep, duplicate, weekdays, delete }

/// Lets the user edit [block], which is a new one while its id is empty. The
/// caller stores the result.
///
/// Closing the dialog keeps the edits, since undo takes them back. Only a new
/// block that was not touched is dropped: then the result is null.
Future<({ScheduleBlock block, BlockAction action})?> editBlock(
  BuildContext context,
  ScheduleBlock block,
) async {
  var edited = block;
  final action = await showBorrdDialog<BlockAction>(
    context,
    title: block.id.isEmpty ? 'New block' : 'Edit block',
    builder: (_) => _BlockEditor(block, onChanged: (b) => edited = b),
  );
  if (action == null && block.id.isEmpty && edited == block) return null;
  return (block: edited, action: action ?? BlockAction.keep);
}

class _BlockEditor extends ConsumerStatefulWidget {
  const _BlockEditor(this.block, {required this.onChanged});

  final ScheduleBlock block;
  final ValueChanged<ScheduleBlock> onChanged;

  @override
  ConsumerState<_BlockEditor> createState() => _BlockEditorState();
}

class _BlockEditorState extends ConsumerState<_BlockEditor> {
  late ScheduleBlock _block = widget.block;

  void _change(ScheduleBlock block) {
    setState(() => _block = block);
    widget.onChanged(block);
  }

  void _close(BlockAction action) => Navigator.pop(context, action);

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final (weekStart, time24) = ref.watch(
      settingsProvider.select((s) => (s.weekStart.weekday, s.time24)),
    );
    final isNew = widget.block.id.isEmpty;
    final overlap = overlapText(
      _block,
      overlapping(_block, ref.watch(scheduleBlocksProvider)),
    );
    // Blocks from elsewhere can lie outside the hours offered here.
    final hours = {
      for (var h = firstHour; h < lastHour; h++) h,
      _block.hour,
    }.toList()..sort();
    final lengths = {
      for (var l = 1; l <= lastHour - _block.hour; l++) l,
      _block.length,
    }.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: 'Name',
          child: TextInput(
            initialValue: _block.name,
            hint: 'Lecture, gym, study time…',
            autofocus: isNew,
            onChanged: (text) => _change(_block.copyWith(name: text)),
            onSubmitted: (_) => _close(BlockAction.keep),
          ),
        ),
        Field(
          label: 'Day',
          child: Seg<int>(
            options: [
              for (var i = 0; i < 7; i++)
                ((weekStart + i) % 7, shortWeekday((weekStart + i) % 7)),
            ],
            value: _block.day,
            onChanged: (day) => _change(_block.copyWith(day: day)),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [
            Expanded(
              child: Field(
                label: 'Starts',
                child: SelectInput<int>(
                  options: [
                    for (final h in hours) (h, hourText(h, time24: time24)),
                  ],
                  value: _block.hour,
                  onChanged: (hour) => _change(
                    _block.copyWith(
                      hour: hour,
                      length: _block.length.clamp(
                        1,
                        hour < lastHour ? lastHour - hour : 24 - hour,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Field(
                label: 'Length',
                child: SelectInput<int>(
                  options: [for (final l in lengths) (l, '$l h')],
                  value: _block.length,
                  onChanged: (l) => _change(_block.copyWith(length: l)),
                ),
              ),
            ),
          ],
        ),
        Field(
          label: 'Type',
          child: Seg<Category>(
            options: [
              for (final MapEntry(:key, :value) in typeNames.entries)
                (key, value),
            ],
            value: _block.category,
            onChanged: (c) => _change(_block.copyWith(category: c)),
          ),
        ),
        if (overlap != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                overlap,
                style: body(context, size: 14.4, color: tokens.accent),
              ),
            ),
          ),
        Text(
          'Repeats every week.',
          style: body(context, size: 13.6, color: tokens.mute),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              isNew ? 'Add block' : 'Done',
              primary: true,
              onPressed: () => _close(BlockAction.keep),
            ),
            if (!isNew)
              Btn('Duplicate', onPressed: () => _close(BlockAction.duplicate)),
            Btn(
              'Copy to every weekday',
              onPressed: () => _close(BlockAction.weekdays),
            ),
            if (!isNew)
              Btn(
                'Delete',
                icon: Icons.delete_outline,
                onPressed: () => _close(BlockAction.delete),
              ),
          ],
        ),
      ],
    );
  }
}

/// Shows [block] in full. True when the user wants to edit it.
Future<bool> showBlock(
  BuildContext context,
  ScheduleBlock block, {
  required bool time24,
}) async =>
    await showBorrdDialog<bool>(
      context,
      title: blockName(block),
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            'Every ${longWeekday(block.day)}, '
            '${blockTime(block, time24: time24)}\n'
            '${typeNames[block.category]}',
          ),
          Btn('Edit', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    ) ??
    false;
