import '../../core/day.dart';
import '../record.dart';
import 'model.dart';

class Task extends Model {
  const Task({
    required this.id,
    required this.title,
    this.due,
    this.goalId,
    this.doneAt,
    this.minutes = 15,
  });

  factory Task.fromRecord(Record r) => Task(
    id: r.id,
    title: readText(r.fields['title']),
    due: readDayOrNull(r.fields['due']),
    goalId: readTextOrNull(r.fields['goalId']),
    doneAt: readInstantOrNull(r.fields['doneAt']),
    minutes: readInt(r.fields['minutes'], or: 15),
  );

  static const typeName = 'task';

  @override
  final String id;
  final String title;
  final Day? due;
  final String? goalId;
  final DateTime? doneAt;

  /// How long the task is expected to take.
  final int minutes;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'title': title,
    'due': due?.key,
    'goalId': goalId,
    'doneAt': doneAt == null ? null : writeInstant(doneAt!),
    'minutes': minutes,
  };

  Task copyWith({
    String? title,
    Object? due = keep,
    Object? goalId = keep,
    Object? doneAt = keep,
    int? minutes,
  }) => Task(
    id: id,
    title: title ?? this.title,
    due: orKeep(due, this.due),
    goalId: orKeep(goalId, this.goalId),
    doneAt: orKeep(doneAt, this.doneAt),
    minutes: minutes ?? this.minutes,
  );
}

class Goal extends Model {
  const Goal({required this.id, required this.title, this.percent = 0});

  factory Goal.fromRecord(Record r) => Goal(
    id: r.id,
    title: readText(r.fields['title']),
    percent: readInt(r.fields['percent'], max: 100),
  );

  static const typeName = 'goal';

  @override
  final String id;
  final String title;

  /// Progress from 0 to 100.
  final int percent;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {'title': title, 'percent': percent};

  Goal copyWith({String? title, int? percent}) => Goal(
    id: id,
    title: title ?? this.title,
    percent: percent ?? this.percent,
  );
}

enum RepeatUnit { day, week, month, year }

/// How an event repeats, for example every 3 months.
class EventRepeat {
  const EventRepeat(this.unit, {this.every = 1, this.until});

  /// Null for anything that is not a rule known here.
  static EventRepeat? read(Object? value) {
    if (value is! Map) return null;
    for (final unit in RepeatUnit.values) {
      if (unit.name != value['unit']) continue;
      return EventRepeat(
        unit,
        every: readInt(value['every'], or: 1, min: 1, max: most),
        until: readDayOrNull(value['until']),
      );
    }
    return null;
  }

  /// The largest [every].
  static const most = 99;

  final RepeatUnit unit;
  final int every;

  /// The last day on which it may start, or null for no end.
  final Day? until;

  /// The day of the repetition [step], where 0 is [first] itself. Months
  /// without that date have it on their last day.
  Day dayAt(Day first, int step) {
    final by = step * every;
    switch (unit) {
      case RepeatUnit.day:
        return first.addDays(by);
      case RepeatUnit.week:
        return first.addDays(by * 7);
      case RepeatUnit.month || RepeatUnit.year:
        final months = unit == RepeatUnit.month ? by : by * 12;
        final last = Day(first.year, first.month + months + 1, 0);
        return first.date >= last.date
            ? last
            : Day(last.year, last.month, first.date);
    }
  }

  /// `every month`, `every 3 months`.
  String get words =>
      every == 1 ? 'every ${unit.name}' : 'every $every ${unit.name}s';

  Map<String, Object?> toJson() => {
    'unit': unit.name,
    'every': every,
    'until': until?.key,
  };

  @override
  bool operator ==(Object other) =>
      other is EventRepeat &&
      other.unit == unit &&
      other.every == every &&
      other.until == until;

  @override
  int get hashCode => Object.hash(unit, every, until);
}

class CalEvent extends Model {
  const CalEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.notes = '',
    this.tags = const [],
    this.repeat,
    this.skipped = const [],
  });

  factory CalEvent.fromRecord(Record r) {
    final start = readInstant(r.fields['start']);
    final end =
        readInstantOrNull(r.fields['end']) ??
        start.add(const Duration(hours: 1));
    return CalEvent(
      id: r.id,
      title: readText(r.fields['title']),
      start: start,
      end: end.isBefore(start) ? start : end,
      notes: readText(r.fields['notes']),
      tags: readTexts(r.fields['tags']),
      repeat: EventRepeat.read(r.fields['repeat']),
      skipped: [
        for (final day in readTexts(r.fields['skipped'])) ?readDayOrNull(day),
      ],
    );
  }

  static const typeName = 'event';

  @override
  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final String notes;

  /// Ids of its tags.
  final List<String> tags;

  /// How it happens again after [start]. `eventsBetween` has the dates.
  final EventRepeat? repeat;

  /// The days on which a repeating event does not start after all.
  final List<Day> skipped;

  /// Whether it lasts whole days here, from midnight to midnight. Such events
  /// say what a day is about, and leave its time free.
  bool get isAllDay {
    bool midnight(DateTime time) => time.hour == 0 && time.minute == 0;
    return end.isAfter(start) &&
        midnight(start.toLocal()) &&
        midnight(end.toLocal());
  }

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'title': title,
    'start': writeInstant(start),
    'end': writeInstant(end),
    'notes': notes,
    'tags': tags,
    'repeat': repeat?.toJson(),
    'skipped': [for (final day in skipped) day.key],
  };

  CalEvent copyWith({
    String? title,
    DateTime? start,
    DateTime? end,
    String? notes,
    List<String>? tags,
    Object? repeat = keep,
    List<Day>? skipped,
  }) => CalEvent(
    id: id,
    title: title ?? this.title,
    start: start ?? this.start,
    end: end ?? this.end,
    notes: notes ?? this.notes,
    tags: tags ?? this.tags,
    repeat: orKeep(repeat, this.repeat),
    skipped: skipped ?? this.skipped,
  );
}

/// A calendar on the web that the user follows. Its events stay on each device
/// and cannot be changed.
class CalFeed extends Model {
  const CalFeed({
    required this.id,
    required this.name,
    required this.url,
    this.isOn = true,
    this.tags = const [],
  });

  factory CalFeed.fromRecord(Record r) => CalFeed(
    id: r.id,
    name: readText(r.fields['name']),
    url: readText(r.fields['url']),
    isOn: r.fields['isOn'] != false,
    tags: readTexts(r.fields['tags']),
  );

  static const typeName = 'feed';

  @override
  final String id;
  final String name;
  final String url;

  /// Whether its events are shown.
  final bool isOn;

  /// Ids of the tags that its events get.
  final List<String> tags;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'name': name,
    'url': url,
    'isOn': isOn,
    'tags': tags,
  };

  CalFeed copyWith({
    String? name,
    String? url,
    bool? isOn,
    List<String>? tags,
  }) => CalFeed(
    id: id,
    name: name ?? this.name,
    url: url ?? this.url,
    isOn: isOn ?? this.isOn,
    tags: tags ?? this.tags,
  );
}

/// What may happen with reviews during a block: [none] keeps it free of them,
/// [allowed] lets them be planned there when there is no better time, and
/// [window] is time set aside for them.
enum BlockReviews { none, allowed, window }

/// A block that repeats every week.
class ScheduleBlock extends Model {
  const ScheduleBlock({
    required this.id,
    required this.name,
    required this.day,
    required this.hour,
    this.length = 1,
    this.tags = const [],
    this.reviews = BlockReviews.none,
  });

  factory ScheduleBlock.fromRecord(Record r) => ScheduleBlock(
    id: r.id,
    name: readText(r.fields['name']),
    day: readInt(r.fields['day'], max: 6),
    hour: readInt(r.fields['hour'], max: 23),
    length: readInt(r.fields['length'], or: 1, min: 1, max: 24),
    tags: readTexts(r.fields['tags']),
    reviews: readEnum(
      BlockReviews.values,
      r.fields['reviews'],
      // Blocks had a category before, which said this too.
      switch (r.fields['category']) {
        'review' => BlockReviews.window,
        'study' => BlockReviews.allowed,
        _ => BlockReviews.none,
      },
    ),
  );

  static const typeName = 'block';

  @override
  final String id;
  final String name;

  /// Monday is 0, Sunday is 6.
  final int day;

  /// The local hour it starts at.
  final int hour;

  /// Whole hours.
  final int length;

  /// Ids of its tags.
  final List<String> tags;
  final BlockReviews reviews;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'name': name,
    'day': day,
    'hour': hour,
    'length': length,
    'tags': tags,
    'reviews': reviews.name,
  };

  ScheduleBlock copyWith({
    String? name,
    int? day,
    int? hour,
    int? length,
    List<String>? tags,
    BlockReviews? reviews,
  }) => ScheduleBlock(
    id: id,
    name: name ?? this.name,
    day: day ?? this.day,
    hour: hour ?? this.hour,
    length: length ?? this.length,
    tags: tags ?? this.tags,
    reviews: reviews ?? this.reviews,
  );
}

enum CaptureKind { task, note, card, event, diary, session }

/// Quickly captured text that waits to be sorted.
class InboxItem extends Model {
  const InboxItem({
    required this.id,
    required this.text,
    this.kind = CaptureKind.note,
  });

  factory InboxItem.fromRecord(Record r) => InboxItem(
    id: r.id,
    text: readText(r.fields['text']),
    kind: readEnum(CaptureKind.values, r.fields['kind'], CaptureKind.note),
  );

  static const typeName = 'inbox';

  @override
  final String id;
  final String text;
  final CaptureKind kind;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {'text': text, 'kind': kind.name};

  InboxItem copyWith({String? text, CaptureKind? kind}) =>
      InboxItem(id: id, text: text ?? this.text, kind: kind ?? this.kind);
}

/// How the user arranged one page's blocks.
class PageLayout extends Model {
  const PageLayout({
    required this.page,
    this.order = const [],
    this.sizes = const {},
    this.hidden = const [],
  }) : _id = null;

  const PageLayout._(
    this._id, {
    required this.page,
    required this.order,
    required this.sizes,
    required this.hidden,
  });

  factory PageLayout.fromRecord(Record r) {
    final sizes = r.fields['sizes'];
    return PageLayout._(
      r.id,
      page: r.id.startsWith(_prefix)
          ? r.id.substring(_prefix.length)
          : readText(r.fields['page']),
      order: readTexts(r.fields['order']),
      sizes: Map.unmodifiable({
        if (sizes is Map)
          for (final MapEntry(:key, :value) in sizes.entries)
            if (key is String && value is String) key: value,
      }),
      hidden: readTexts(r.fields['hidden']),
    );
  }

  static const typeName = 'layout';
  static const _prefix = 'layout:';

  final String? _id;
  final String page;

  /// Block keys, first to last.
  final List<String> order;

  /// The size name (`S`, `M` or `L`) of each block key.
  final Map<String, String> sizes;

  /// Block keys the user hid.
  final List<String> hidden;

  @override
  String get id => _id ?? '$_prefix$page';

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'page': page,
    'order': order,
    'sizes': sizes,
    'hidden': hidden,
  };

  PageLayout copyWith({
    List<String>? order,
    Map<String, String>? sizes,
    List<String>? hidden,
  }) => PageLayout._(
    _id,
    page: page,
    order: order ?? this.order,
    sizes: sizes ?? this.sizes,
    hidden: hidden ?? this.hidden,
  );
}
