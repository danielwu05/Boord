import 'package:borrd/core/clock.dart';
import 'package:borrd/core/hlc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('text round trips and sorts like the clocks', () {
    final sorted = [
      Hlc(0, 0, 'z'),
      Hlc(9, 0xffff, 'z'),
      Hlc(10, 0, 'a'),
      Hlc(10, 0, 'a-b'),
      Hlc(10, 0, 'b'),
      Hlc(10, 2, 'a'),
      Hlc(10, 10, 'a'),
      Hlc(1766707200000, 0, 'a'),
      Hlc(Hlc.maxMillis, 0, 'a'),
    ];
    for (var i = 0; i < sorted.length; i++) {
      expect(Hlc.parse(sorted[i].toString()), sorted[i]);
      for (var j = 0; j < sorted.length; j++) {
        final byText = sorted[i].toString().compareTo(sorted[j].toString());
        expect(byText.sign, i.compareTo(j).sign);
        expect(sorted[i].compareTo(sorted[j]).sign, i.compareTo(j).sign);
      }
    }
  });

  test('refuses malformed text and devices', () {
    final good = Hlc(10, 1, 'a').toString();
    for (final bad in ['', 'x', '$good ', ' $good', '$goodé']) {
      expect(() => Hlc.parse(bad), throwsFormatException, reason: bad);
    }
    expect(() => Hlc(1, 0, ''), throwsArgumentError);
    expect(() => Hlc(1, 0, 'a b'), throwsArgumentError);
    expect(() => Hlc(-1, 0, 'a'), throwsArgumentError);
    expect(() => Hlc(1, 0x10000, 'a'), throwsArgumentError);
  });

  test(
    'always moves forward, also when the time stands still or goes back',
    () {
      final time = FakeClock(DateTime.utc(2026, 12, 26));
      final clock = HlcClock(time, 'a');
      final first = clock.next();
      expect(first.time.isAtSameMomentAs(time.current), isTrue);
      final second = clock.next();
      time.advance(const Duration(days: -400));
      final third = clock.next();
      time.advance(const Duration(days: 800));
      final fourth = clock.next();
      expect(first.compareTo(second), lessThan(0));
      expect(second.compareTo(third), lessThan(0));
      expect(third.compareTo(fourth), lessThan(0));
      expect(fourth.millis, time.current.millisecondsSinceEpoch);
    },
  );

  test('is later than every observed clock and keeps its own device', () {
    final time = FakeClock(DateTime.utc(2026, 12, 26));
    final clock = HlcClock(time, 'a');
    final ahead = Hlc(time.current.millisecondsSinceEpoch + 5000, 7, 'z');
    clock.observe(ahead);
    clock.observe(Hlc(1, 0, 'z'));
    final next = clock.next();
    expect(next.compareTo(ahead), greaterThan(0));
    expect(next.device, 'a');
  });

  test('a full counter moves on to the next millisecond', () {
    final clock = HlcClock(FakeClock(DateTime.utc(2026)), 'a');
    final full = Hlc(DateTime.utc(2026).millisecondsSinceEpoch, 0xffff, 'z');
    clock.observe(full);
    expect(clock.next(), Hlc(full.millis + 1, 0, 'a'));
  });

  test('a time before 1970 still gives a valid clock', () {
    final clock = HlcClock(FakeClock(DateTime.utc(1960)), 'a');
    expect(clock.next().compareTo(clock.next()), lessThan(0));
  });
}
