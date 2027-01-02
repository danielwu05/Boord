import 'package:borrd/core/day.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/mail/mail_when.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A Wednesday.
  final sent = DateTime(2026, 12, 16, 9);

  (Day, String?, int?)? find(
    String subject, [
    String text = '',
    DateOrder order = DateOrder.dmy,
  ]) {
    final when = findWhen(subject, text, sent: sent, order: order);
    if (when == null) return null;
    final start = when.start;
    return (
      when.day,
      start == null
          ? null
          : '${start.hour}:${start.minute.toString().padLeft(2, '0')}',
      when.minutes,
    );
  }

  test('written dates', () {
    expect(find('Due 20 December'), (Day(2026, 12, 20), null, null));
    expect(find('On the 3rd of January'), (Day(2027, 1, 3), null, null));
    expect(find('March 4th, 2027'), (Day(2027, 3, 4), null, null));
    expect(find('2027-02-01'), (Day(2027, 2, 1), null, null));
    expect(find('12.01.2027'), (Day(2027, 1, 12), null, null));
    expect(find('12/01/2027', '', DateOrder.mdy), (
      Day(2027, 12, 1),
      null,
      null,
    ));
    expect(find('12/31/2026'), (
      Day(2026, 12, 31),
      null,
      null,
    ), reason: 'there is no month 31');
  });

  test('a time beside the date or on a line below', () {
    expect(find('Meeting', 'The exam is on 12 January 2027 at 10:30.'), (
      Day(2027, 1, 12),
      '10:30',
      null,
    ));
    expect(
      find('Meeting', 'Date: 12 January 2027\nTime: 14:00\nPlace: Room 4'),
      (Day(2027, 1, 12), '14:00', null),
    );
  });

  test('words count from the day the email was sent', () {
    expect(find('Dinner', 'Are you free on Friday at 19:30?'), (
      Day(2026, 12, 18),
      '19:30',
      null,
    ));
    expect(find('See you tomorrow')?.$1, Day(2026, 12, 17));
  });

  test('no date where there is none', () {
    expect(find('Hello', 'How are you? Call 030/123456 or 1.2.3'), isNull);
    expect(find('32 January 2027'), isNull);
    expect(find('30 February 2027'), isNull);
    expect(find('Re: it', '> We meet on 12 January 2027'), isNull);
    expect(find('Open until 18:00'), isNull);
  });
}
