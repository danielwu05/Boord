import 'dart:async';

import 'package:flutter/material.dart'
    show Icons, MaterialPageRoute, SelectableText;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/calendar_files/ics.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/files.dart';
import '../../platform/links.dart';
import '../../platform/mail_cache.dart';
import '../../platform/mail_server.dart';
import '../../shell/confirm.dart';
import '../../shell/format.dart';
import '../../shell/lock_providers.dart';
import '../../shell/problem.dart';
import '../../shell/tag_picker.dart';
import '../../shell/try_write.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import '../calendar/event_editor.dart';
import '../planner/task_dialog.dart';
import '../reader/books.dart';
import '../reader/epub.dart' show BookException;
import 'mail_content.dart';
import 'mail_html.dart';
import 'mail_list.dart';
import 'mail_state.dart';
import 'mail_when.dart';

/// Opens an email over the whole app.
Future<void> openMail(BuildContext context, String key) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (context) => ColoredBox(
          color: BorrdTheme.of(context).background,
          child: DefaultTextStyle(
            style: body(context),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: MailView(
                  key: ValueKey(key),
                  mail: key,
                  onClose: () => Navigator.maybePop(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// An email with everything that can be done with it. It scrolls.
class MailView extends ConsumerStatefulWidget {
  const MailView({super.key, required this.mail, this.onClose});

  /// The `MailItem.key`.
  final String mail;

  /// Called when the email left the inbox, and by a button to go back. Without
  /// it there is none.
  final VoidCallback? onClose;

  @override
  ConsumerState<MailView> createState() => _MailViewState();
}

class _MailViewState extends ConsumerState<MailView> {
  bool _online = false, _tagging = false, _busy = false;
  String? _problem, _said;
  String _newTag = '';
  int? _newColor;

  /// What was shown last, for while the email is being removed.
  MailItem? _last;

  MailBoxes get _mail => ref.read(mailProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Opening an email reads it, as soon as its text is there.
    ref.listenManual(mailContentProvider(widget.mail), (_, content) {
      if (!content.hasValue) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_do(() => _mail.mark(widget.mail, seen: true)));
      });
    }, fireImmediately: true);
  }

  Future<bool> _do(Future<void> Function() work) async {
    String? problem;
    try {
      await work();
    } on MailException catch (error) {
      problem = error.message;
    } catch (error) {
      problem = 'That did not work. $error';
    }
    if (mounted) setState(() => _problem = problem);
    return problem == null;
  }

  Future<void> _move(MailPlace place) async {
    setState(() => _busy = true);
    final done = await _do(() => _mail.move(widget.mail, place));
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) widget.onClose?.call();
  }

  String _from(MailItem item) =>
      'From an email by ${mailSender(item)}: ${mailSubject(item)}';

  Future<void> _event(MailItem item, MailContent content) async {
    final now = ref.read(clockProvider).now();
    final tags = ref.read(mailTagsProvider)[item.markId] ?? const <String>[];
    final invited = content.calendar == null
        ? null
        : readIcs(
            content.calendar!,
            from: now.subtract(const Duration(days: 366)),
            to: now.add(const Duration(days: 3 * 366)),
          )?.firstOrNull;
    final CalEvent event;
    if (invited != null) {
      event = CalEvent(
        id: '',
        title: invited.title,
        start: invited.start,
        end: invited.end,
        notes: [
          if (invited.notes.isNotEmpty) invited.notes,
          _from(item),
        ].join('\n\n'),
        tags: tags,
      );
    } else {
      final when = findWhen(
        item.head.subject,
        mailText(content),
        sent: item.head.at,
        order: ref.read(settingsProvider).dateFormat,
      );
      final Day day = when?.day ?? ref.read(todayProvider);
      final start = when?.start;
      event = CalEvent(
        id: '',
        title: mailSubject(item),
        start: start ?? day.at(0),
        end: start == null
            ? day.addDays(1).at(0)
            : start.add(Duration(minutes: when?.minutes ?? 60)),
        notes: _from(item),
        tags: tags,
      );
      setState(
        () => _said = when == null
            ? 'No date was found in this email, so the event starts today.'
            : null,
      );
    }
    await editEvent(context, event);
  }

  Future<void> _task(MailItem item, MailContent content) => editTask(
    context,
    Task(
      id: '',
      title: mailSubject(item),
      due: findWhen(
        item.head.subject,
        mailText(content),
        sent: item.head.at,
        order: ref.read(settingsProvider).dateFormat,
      )?.day,
    ),
  );

  void _note(MailItem item) {
    final saved = tryWrite(
      context,
      () => ref
          .read(inboxItemRepoProvider)
          .save(
            InboxItem(id: '', text: _from(item)),
            message: 'Noted the email "${mailSubject(item)}"',
          ),
    );
    if (saved) setState(() => _said = 'Noted in the inbox on Today.');
  }

  Future<void> _save(MailFile file) async {
    await _do(() async {
      try {
        final saved = await ref.read(filesProvider).save(file.name, file.bytes);
        if (saved && mounted) setState(() => _said = '${file.name} was saved.');
      } on FilesException catch (error) {
        throw MailException(error.message);
      }
    });
  }

  Future<void> _toReader(MailFile file) async {
    await _do(() async {
      try {
        final book = await storeBook(ref, PickedFile(file.name, file.bytes));
        if (mounted) {
          setState(() => _said = '"${bookTitle(book)}" is in the Reader.');
        }
      } on BookException catch (error) {
        throw MailException(error.message);
      }
    });
  }

  Future<void> _link(Uri link) async {
    // The text of a link can say something else than where it leads.
    final sure = await confirm(
      context,
      title: link.scheme == 'mailto'
          ? 'Write to this address?'
          : 'Open this link?',
      text: link.scheme == 'mailto' ? link.path : '$link',
      action: 'Open',
    );
    if (!sure || !mounted) return;
    final opened = await ref.read(linksProvider)(link);
    if (!opened && mounted) {
      setState(() => _problem = 'No app on this device could open the link.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = BorrdTheme.of(context);
    final now = ref.watch(mailProvider.select((s) => s.byKey(widget.mail)));
    final item = _last = now ?? _last;
    if (item == null) {
      return const Center(child: Empty('This email is no longer here.'));
    }
    final head = item.head;
    final content = ref.watch(mailContentProvider(widget.mail));
    final ready = content.value;
    final settings = ref.watch(settingsProvider);
    final accounts = ref.watch(mailAccountsProvider);
    final account = accounts.where((a) => a.id == item.account).firstOrNull;
    final tags = ref.watch(mailTagsProvider)[item.markId] ?? const <String>[];
    final mute = body(context, size: 13.6, color: tokens.mute);
    final day = Day.of(head.at.toLocal());
    final gone = now == null || _busy;
    void setTags(List<String> ids) =>
        tryWrite(context, () => _mail.setTags(item, ids));
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 76),
      children: [
        if (widget.onClose case final close?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconBtn(
                Icons.arrow_back,
                label: 'Back to the inbox',
                onPressed: close,
              ),
            ),
          ),
        Semantics(
          header: true,
          child: SelectableText(
            mailSubject(item),
            style: display(context, size: 21, weight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(
          // The address too, as anyone can write any name.
          head.address.isEmpty || head.address == head.sender
              ? mailSender(item)
              : '${mailSender(item)} <${head.address}>',
          style: body(context, weight: FontWeight.w600),
        ),
        Text(
          [
            '${formatLongDay(day, settings.dateFormat)} ${day.year}, '
                '${formatTime(head.at.toLocal(), time24: settings.time24)}',
            if (account != null) 'in ${account.address}',
          ].join(' · '),
          style: mute,
        ),
        if (head.to.isNotEmpty) Text('To ${head.to}', style: mute),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              'Event',
              icon: Icons.add,
              small: true,
              primary: true,
              onPressed: ready == null ? null : () => _event(item, ready),
            ),
            Btn(
              'Task',
              icon: Icons.add,
              small: true,
              onPressed: ready == null ? null : () => _task(item, ready),
            ),
            Btn(
              'Note',
              icon: Icons.add,
              small: true,
              onPressed: () => _note(item),
            ),
            Btn(
              'Tags',
              small: true,
              onPressed: () => setState(() => _tagging = !_tagging),
            ),
            Btn(
              head.flagged ? 'Remove the flag' : 'Flag',
              small: true,
              onPressed: gone
                  ? null
                  : () => _do(
                      () => _mail.mark(widget.mail, flagged: !head.flagged),
                    ),
            ),
            Btn(
              head.seen ? 'Mark unread' : 'Mark read',
              small: true,
              onPressed: gone
                  ? null
                  : () => _do(() => _mail.mark(widget.mail, seen: !head.seen)),
            ),
            Btn(
              'Archive',
              small: true,
              onPressed: gone ? null : () => _move(MailPlace.archive),
            ),
            Btn(
              'Delete',
              small: true,
              onPressed: gone ? null : () => _move(MailPlace.trash),
            ),
          ],
        ),
        if (_tagging || tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TagPicker(
              selected: tags,
              onChanged: setTags,
              text: _newTag,
              color: _newColor,
              onTyped: (text) => _newTag = text,
              onColor: (color) => _newColor = color,
            ),
          ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Problem(problem),
          ),
        if (_said case final said?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(liveRegion: true, child: Text(said, style: mute)),
          ),
        const SizedBox(height: 14),
        ...switch (content) {
          AsyncData(:final value) => _content(context, value),
          AsyncError(:final error) => [
            Problem(
              error is MailException
                  ? error.message
                  : 'This email could not be read.',
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                'Try again',
                onPressed: () =>
                    ref.invalidate(mailContentProvider(widget.mail)),
              ),
            ),
          ],
          _ => [const Empty('Getting the email…')],
        },
      ],
    );
  }

  List<Widget> _content(BuildContext context, MailContent content) {
    final tokens = BorrdTheme.of(context);
    final html = content.html;
    return [
      for (final file in content.files)
        ListRow(
          text: file.name,
          sub: _size(file.bytes.length),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              if (RegExp(
                r'\.(pdf|epub)$',
                caseSensitive: false,
              ).hasMatch(file.name))
                Btn(
                  'To the Reader',
                  small: true,
                  onPressed: () => _toReader(file),
                ),
              Btn('Save', small: true, onPressed: () => _save(file)),
            ],
          ),
        ),
      if (content.files.isNotEmpty) const SizedBox(height: 14),
      if (html != null) ...[
        if (!_online && MailHtml.hasRemote(html))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Pictures from the internet are not loaded, as they tell the '
                  'sender that you opened this.',
                  style: body(context, size: 13.6, color: tokens.mute),
                ),
                Btn(
                  'Show pictures',
                  small: true,
                  onPressed: () => setState(() => _online = true),
                ),
              ],
            ),
          ),
        // Emails are made for white paper, and say so only for their text.
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xffffffff),
            border: Border.all(color: tokens.line),
            borderRadius: BorderRadius.circular(tokens.r1),
          ),
          child: MailHtml(
            html: html,
            pictures: content.pictures,
            online: _online,
            onLink: _link,
          ),
        ),
      ] else if (content.text.isEmpty)
        const Empty('This email has no text.')
      else
        SelectableText(
          content.text,
          style: body(context).copyWith(height: 1.5),
        ),
    ];
  }

  static String _size(int bytes) => bytes < 1000
      ? '$bytes bytes'
      : bytes < 1000000
      ? '${(bytes / 1000).round()} KB'
      : '${(bytes / 1000000).toStringAsFixed(1)} MB';
}
