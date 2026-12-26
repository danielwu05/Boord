import 'package:borrd/features/today/greeting.dart';
import 'package:flutter_test/flutter_test.dart';

String at(int hour, [int minute = 0, String name = 'Ana']) =>
    greeting(DateTime(2026, 12, 31, hour, minute), name);

void main() {
  test('boundaries', () {
    expect(at(0), 'Good evening, Ana');
    expect(at(4, 59), 'Good evening, Ana');
    expect(at(5), 'Good morning, Ana');
    expect(at(11, 59), 'Good morning, Ana');
    expect(at(12), 'Good afternoon, Ana');
    expect(at(17, 59), 'Good afternoon, Ana');
    expect(at(18), 'Good evening, Ana');
    expect(at(23, 59), 'Good evening, Ana');
  });

  test('blank name adds nothing', () {
    expect(at(9, 0, ''), 'Good morning');
    expect(at(9, 0, '  \t\n '), 'Good morning');
  });

  test('name is trimmed; accents and length are kept', () {
    expect(at(9, 0, '  João  '), 'Good morning, João');
    final long = 'é' * 10000;
    expect(at(9, 0, long), 'Good morning, $long');
  });
}
