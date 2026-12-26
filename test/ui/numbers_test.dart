import 'package:borrd/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fmt groups thousands and shortens from ten thousand', () {
    const cases = {
      0: '0',
      999: '999',
      9999: '9,999',
      10000: '10k',
      12840: '12.8k',
      99999: '100k',
      128400: '128k',
      999499: '999k',
      999500: '1M',
      1240000: '1.2M',
      -1200: '-1,200',
      -12840: '-12.8k',
    };
    cases.forEach((n, text) => expect(fmt(n), text, reason: '$n'));
  });

  test('cap stops at 999+', () {
    expect(cap(0), '0');
    expect(cap(999), '999');
    expect(cap(1000), '999+');
  });

  test('full writes every digit', () => expect(full(12840), '12,840'));

  test('screen size follows the width', () {
    final cases = {
      390.0: ScreenSize.phone,
      640.0: ScreenSize.phone,
      641.0: ScreenSize.tablet,
      1000.0: ScreenSize.tablet,
      1001.0: ScreenSize.desktop,
      1699.0: ScreenSize.desktop,
      1700.0: ScreenSize.wide,
    };
    cases.forEach((w, size) => expect(ScreenSize.forWidth(w), size));
  });
}
