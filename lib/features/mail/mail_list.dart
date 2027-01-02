import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/day.dart';
import '../../data/providers.dart';
import '../../platform/mail_cache.dart';
import '../../shell/format.dart';
import '../../shell/tags.dart';
import '../../shell/text_match.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/list_row.dart' show RowLine;
import '../../ui/ui.dart';

String mailSubject(MailItem item) =>
    item.head.subject.isEmpty ? '(No subject)' : item.head.subject;

String mailSender(MailItem item) =>
    item.head.sender.isEmpty ? 'Unknown sender' : item.head.sender;

/// The tags of emails, by `MailItem.markId`.
final mailTagsProvider = Provider<Map<String, List<String>>>(
  (ref) => {
    for (final mark in ref.watch(mailMarksProvider)) mark.id: mark.tags,
  },
);

/// Which emails to show.
@immutable
class MailFilter {
  const MailFilter({
    this.accounts = const {},
    this.tags = const {},
    this.unread = false,
    this.flagged = false,
    this.text = '',
  });

  /// Ids. Empty for all.
  final Set<String> accounts;

  /// Ids of tags. An email needs one of them, unless there are none.
  final Set<String> tags;
  final bool unread, flagged;
  final String text;

  MailFilter copyWith({
    Set<String>? accounts,
    Set<String>? tags,
    bool? unread,
    bool? flagged,
    String? text,
  }) => MailFilter(
    accounts: accounts ?? this.accounts,
    tags: tags ?? this.tags,
    unread: unread ?? this.unread,
    flagged: flagged ?? this.flagged,
    text: text ?? this.text,
  );

  List<MailItem> of(
    List<MailItem> items,
    Map<String, List<String>> tagsOf, {
    bool withText = true,
  }) => [
    for (final item in items)
      if ((accounts.isEmpty || accounts.contains(item.account)) &&
          (!unread || !item.head.seen) &&
          (!flagged || item.head.flagged) &&
          (tags.isEmpty ||
              (tagsOf[item.markId] ?? const []).any(tags.contains)) &&
          (!withText ||
              text.trim().isEmpty ||
              textMatches(
                '${item.head.subject} ${item.head.sender} ${item.head.address}',
                text,
              )))
        item,
  ];
}

/// An email in a list.
class MailRow extends ConsumerWidget {
  const MailRow(this.item, {super.key, this.selected = false, this.onTap});

  final MailItem item;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = BorrdTheme.of(context);
    final head = item.head;
    final accounts = ref.watch(mailAccountsProvider);
    final address = accounts.length < 2
        ? null
        : accounts.where((a) => a.id == item.account).firstOrNull?.address;
    final tags = ref.watch(mailTagsProvider.select((t) => t[item.markId]));
    final mute = body(context, size: 13.6, color: tokens.mute);
    final strong = head.seen ? FontWeight.w400 : FontWeight.w700;
    return Semantics(
      selected: selected,
      child: RowLine(
        color: tokens.line,
        child: Pressable(
          onTap: onTap,
          radius: tokens.r1,
          builder: (context, active) => OpensInFull(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
              decoration: BoxDecoration(
                color: selected
                    ? tokens.accentSoft
                    : active
                    ? tokens.fill
                    : null,
                borderRadius: BorderRadius.circular(tokens.r1),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: head.seen
                        ? const SizedBox(width: 10)
                        : Semantics(
                            label: 'Unread',
                            child: Dot(color: tokens.accent, size: 10),
                          ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                mailSender(item),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: body(context, weight: strong),
                              ),
                            ),
                            Text(mailTime(ref, head.at), style: mute),
                          ],
                        ),
                        Text(
                          mailSubject(item),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: body(context, size: 14.4, weight: strong),
                        ),
                        if ([
                              if (head.flagged) 'Flagged',
                              if (head.hasFiles) 'Attachment',
                              ?address,
                            ]
                            case final facts when facts.isNotEmpty)
                          Text(
                            facts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mute,
                          ),
                        if (tags != null && tags.isNotEmpty)
                          TagChips(ids: tags, tags: ref.watch(tagsProvider)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The time of an email from today, and the day of an older one.
String mailTime(WidgetRef ref, DateTime at) {
  final today = ref.watch(todayProvider);
  final settings = ref.watch(settingsProvider);
  final day = Day.of(at.toLocal());
  return switch (today.diff(day)) {
    <= 0 => formatTime(at.toLocal(), time24: settings.time24),
    < 300 => formatShortDay(day, settings.dateFormat),
    _ => formatDate(day, settings.dateFormat),
  };
}
