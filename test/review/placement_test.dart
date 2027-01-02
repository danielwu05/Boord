import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/review/placement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _day = Day(2026, 5, 20); // a Wednesday

ScheduleBlock _block(
  BlockReviews reviews,
  int hour,
  int length, {
  int day = 2,
}) => ScheduleBlock(
  id: '$reviews$day$hour',
  name: '',
  day: day,
  hour: hour,
  length: length,
  reviews: reviews,
);

CalEvent _event(DateTime start, DateTime end) =>
    CalEvent(id: '$start', title: '', start: start.toUtc(), end: end.toUtc());

List<PlacedReview> _place(
  int minutes, {
  Day? day,
  List<ScheduleBlock> blocks = const [],
  List<CalEvent> events = const [],
  bool useWindows = true,
  bool useFreeTime = true,
  bool protectBusy = true,
  DateTime? notBefore,
}) => placeReviews(
  day: day ?? _day,
  minutes: minutes,
  blocks: blocks,
  events: events,
  useWindows: useWindows,
  useFreeTime: useFreeTime,
  protectBusy: protectBusy,
  notBefore: notBefore,
);

/// `HH:mm-HH:mm` in local time.
List<String> _times(List<PlacedReview> placed) {
  String hm(DateTime t) => t.toString().substring(11, 16);
  return [for (final p in placed) '${hm(p.start)}-${hm(p.end)}'];
}

void main() {
  final window = _block(BlockReviews.window, 18, 2);

  test('review windows come first, then the earliest free time', () {
    expect(_times(_place(60, blocks: [window])), ['18:00-19:00']);
    expect(_times(_place(150, blocks: [window])), [
      '07:00-07:30',
      '18:00-20:00',
    ]);
    expect(_times(_place(30)), ['07:00-07:30']);
  });

  test('switches turn windows and free time off', () {
    expect(_times(_place(150, blocks: [window], useFreeTime: false)), [
      '18:00-20:00',
    ]);
    expect(_times(_place(30, blocks: [window], useWindows: false)), [
      '07:00-07:30',
    ]);
    expect(
      _place(30, blocks: [window], useWindows: false, useFreeTime: false),
      isEmpty,
    );
    expect(_place(0, blocks: [window]), isEmpty);
  });

  test('splits around an event', () {
    final events = [_event(_day.at(18, 30), _day.at(19))];
    expect(_times(_place(60, blocks: [window], events: events)), [
      '18:00-18:30',
      '19:00-19:30',
    ]);
  });

  test('never covers a class or personal block, nor any event', () {
    final blocks = [
      window,
      _block(BlockReviews.none, 19, 3),
      _block(BlockReviews.none, 7, 2),
      _block(BlockReviews.allowed, 10, 1),
    ];
    final events = [_event(_day.at(9, 15), _day.at(9, 45))];
    final placed = _place(2000, blocks: blocks, events: events);
    expect(_times(placed), ['09:00-09:15', '09:45-19:00', '22:00-23:00']);
  });

  test('classes and personal blocks can be opened up, events cannot', () {
    final placed = _place(
      2000,
      blocks: [_block(BlockReviews.none, 7, 4)],
      events: [_event(_day.at(8), _day.at(9))],
      protectBusy: false,
    );
    expect(_times(placed), ['07:00-08:00', '09:00-23:00']);
  });

  test('blocks count only on their weekday', () {
    final other = _block(BlockReviews.window, 18, 2, day: 3);
    expect(_place(30, blocks: [other], useFreeTime: false), isEmpty);
    expect(
      _times(
        _place(30, day: _day.addDays(8), blocks: [other], useFreeTime: false),
      ),
      ['18:00-18:30'],
    );
  });

  test('a block past midnight continues on the next day', () {
    final night = _block(BlockReviews.window, 22, 4);
    expect(
      _place(500, blocks: [night], useFreeTime: false).single.minutes,
      120,
    );
    expect(
      _times(
        _place(500, day: _day.addDays(1), blocks: [night], useFreeTime: false),
      ),
      ['00:00-02:00'],
    );
    final sunday = _block(BlockReviews.window, 23, 2, day: 6);
    expect(
      _place(
        500,
        day: Day(2026, 5, 25),
        blocks: [sunday],
        useFreeTime: false,
      ).single.minutes,
      60,
    );
  });

  test('overlapping windows are used once', () {
    final placed = _place(
      500,
      blocks: [window, _block(BlockReviews.window, 19, 2)],
      useFreeTime: false,
    );
    expect(_times(placed), ['18:00-21:00']);
  });

  test('nothing starts before notBefore, which is rounded up', () {
    final now = _day.at(18, 20).add(const Duration(seconds: 5));
    final placed = _place(120, blocks: [window], notBefore: now.toUtc());
    expect(_times(placed), ['18:21-20:21']);
    expect(_place(60, notBefore: _day.addDays(1).at(0)), isEmpty);
    expect(_times(_place(60, notBefore: _day.addDays(-1).at(20))), [
      '07:00-08:00',
    ]);
  });

  test('returns what fits and tells the rest', () {
    final placed = _place(150, blocks: [window], useFreeTime: false);
    expect(unplacedMinutes(150, placed), 30);
    expect(unplacedMinutes(60, _place(60)), 0);
    expect(unplacedMinutes(60, const []), 60);
  });

  test('an event over midnight or of no length is handled', () {
    final events = [
      _event(_day.addDays(-1).at(22), _day.at(8)),
      _event(_day.at(9), _day.at(9)),
      _event(_day.at(22), _day.addDays(1).at(3)),
    ];
    expect(_times(_place(2000, events: events)), ['08:00-22:00']);
  });

  test('free time is 07:00 to 23:00 on every day of the year', () {
    for (final day in everyDay()) {
      final placed = _place(5000, day: day).single;
      expect(placed.start, day.at(7));
      expect(placed.end, day.at(23));
      expect(placed.minutes, 16 * 60);
      expect(placed.start.isUtc, isFalse);
    }
  });

  test('real minutes are placed when a window spans a clock change', () {
    for (final day in everyDay()) {
      final early = _block(BlockReviews.window, 0, 5, day: day.weekday);
      final placed = _place(
        1000,
        day: day,
        blocks: [early],
        useFreeTime: false,
      ).single;
      expect(placed.end, day.at(5));
      expect(placed.minutes, day.at(5).difference(day.at(0)).inMinutes);
    }
  });
}
