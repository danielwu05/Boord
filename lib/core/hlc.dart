import 'clock.dart';

/// A hybrid logical clock reading: wall time, a counter for readings within
/// the same millisecond, and the device that made it.
///
/// [toString] has fixed-width numbers, so comparing the text gives the same
/// order as comparing the readings.
class Hlc implements Comparable<Hlc> {
  Hlc(this.millis, this.counter, this.device) {
    RangeError.checkValueInInterval(millis, 0, maxMillis, 'millis');
    RangeError.checkValueInInterval(counter, 0, maxCounter, 'counter');
    if (!_device.hasMatch(device)) {
      throw ArgumentError.value(device, 'device', 'Not a device id');
    }
  }

  /// Reads the text written by [toString]. Throws [FormatException] for
  /// anything else.
  factory Hlc.parse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) throw FormatException('Not a clock reading', text);
    return Hlc(int.parse(m[1]!), int.parse(m[2]!, radix: 16), m[3]!);
  }

  static const maxMillis = 999999999999999;
  static const maxCounter = 0xffff;
  static final _device = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _pattern = RegExp(
    r'^([0-9]{15})-([0-9a-f]{4})-([A-Za-z0-9_-]{1,64})$',
  );

  final int millis;
  final int counter;
  final String device;

  /// The wall time of this reading, in local time.
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(millis);

  @override
  int compareTo(Hlc other) {
    if (millis != other.millis) return millis.compareTo(other.millis);
    if (counter != other.counter) return counter.compareTo(other.counter);
    return device.compareTo(other.device);
  }

  @override
  bool operator ==(Object other) => other is Hlc && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(millis, counter, device);

  @override
  String toString() =>
      '${millis.toString().padLeft(15, '0')}-'
      '${counter.toRadixString(16).padLeft(4, '0')}-$device';
}

/// Hands out readings for one device. Each is later than every reading handed
/// out or observed before, even when the wall clock stands still or goes back.
class HlcClock {
  HlcClock(this._clock, this.device);

  final Clock _clock;
  final String device;
  int _millis = 0;
  int _counter = -1;

  Hlc next() {
    final now = _clock.now().millisecondsSinceEpoch;
    if (now > _millis) {
      _millis = now;
      _counter = 0;
    } else if (_counter < Hlc.maxCounter) {
      _counter++;
    } else {
      _millis++;
      _counter = 0;
    }
    return Hlc(_millis, _counter, device);
  }

  void observe(Hlc other) {
    if (other.millis > _millis) {
      _millis = other.millis;
      _counter = other.counter;
    } else if (other.millis == _millis && other.counter > _counter) {
      _counter = other.counter;
    }
  }
}
