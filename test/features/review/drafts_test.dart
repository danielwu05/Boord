import 'package:borrd/features/review/drafts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  String? stored(World world) => world.store.deviceValue('review.drafts');

  testWidgets('a text that could not be stored is stored later', (
    tester,
  ) async {
    final world = World();
    final drafts = TopicDrafts(world.disk);
    world.disk.failsDeviceValues = true;
    drafts.write('a', 'Half');
    await tester.pump(const Duration(seconds: 1));
    drafts.flush();
    expect(stored(world), isNull);
    expect(drafts.textFor('a'), 'Half');
    world.disk.failsDeviceValues = false;
    drafts.flush();
    expect(stored(world), contains('Half'));

    world.disk.failsDeviceValues = true;
    drafts.remove('a');
    expect(drafts.has('a'), isFalse);
    world.disk.failsDeviceValues = false;
    // By itself, without another change.
    await tester.pump(const Duration(seconds: 10));
    expect(stored(world), isNull);
    drafts.dispose();
  });

  testWidgets('typing takes back that the topic was gone', (tester) async {
    final world = World();
    final drafts = TopicDrafts(world.disk)..write('a', 'Half');
    drafts.dropGone((_) => false);
    expect(stored(world), contains('gone'));
    drafts
      ..write('a', 'Half a thought')
      ..flush();
    expect(stored(world), isNot(contains('gone')));
    drafts.dispose();
  });

  testWidgets('nothing is tried again once it is closed', (tester) async {
    final world = World();
    final drafts = TopicDrafts(world.disk)..write('a', 'Half');
    world.disk.failsDeviceValues = true;
    drafts.dispose();
    world.disk.failsDeviceValues = false;
    await tester.pump(const Duration(seconds: 10));
    expect(stored(world), isNull);
  });
}
