import 'dart:typed_data';

import 'package:borrd/platform/mail_cache.dart';
import 'package:borrd/platform/mail_server.dart';
import 'package:flutter_test/flutter_test.dart';

MailHead _head(int uid, {bool seen = false}) =>
    MailHead(uid: uid, at: DateTime.utc(2026, 7, uid), seen: seen);

void main() {
  late MailCache cache;
  final now = DateTime.utc(2026, 7, 20);
  setUp(() => cache = MailCache.memory());
  tearDown(() => cache.close());

  List<String> keys() => [for (final item in cache.items()) item.key];

  test('takes over what is new, changed and gone', () {
    cache.update(
      'a',
      MailNews(validity: 7, isFresh: true, added: [_head(1), _head(2)]),
      now,
    );
    expect(cache.validity('a'), 7);
    expect(cache.items().every((item) => item.foundAt == null), isTrue);
    cache.keepContent(cache.items().last, Uint8List.fromList([1]));

    cache.update(
      'a',
      MailNews(
        validity: 7,
        isFresh: false,
        added: [_head(3)],
        flags: const {2: (true, true)},
      ),
      now,
    );
    expect(keys(), ['a/3', 'a/2']);
    final [third, second] = cache.items();
    expect((third.foundAt, second.foundAt), (now, null));
    expect((second.head.seen, second.head.flagged), (true, true));
    expect(
      cache.content(MailItem(account: 'a', head: _head(1))),
      isNull,
      reason: 'the content goes with the email',
    );
  });

  test('starts over when the server gave new numbers', () {
    cache.update(
      'a',
      MailNews(validity: 1, isFresh: true, added: [_head(1)]),
      now,
    );
    cache.update(
      'a',
      MailNews(validity: 2, isFresh: true, added: [_head(5)]),
      now,
    );
    expect(keys(), ['a/5']);
  });

  test('accounts that are gone are forgotten', () {
    for (final account in ['a', 'b']) {
      cache.update(
        account,
        MailNews(validity: 1, isFresh: true, added: [_head(1)]),
        now,
      );
    }
    cache.keepOnly({'b'});
    expect(keys(), ['b/1']);
    expect(cache.validity('a'), isNull);
  });

  test('the name for tags is the same in every account', () {
    final head = MailHead(uid: 1, at: now, messageId: '<x@y>');
    final other = MailHead(uid: 9, at: now, messageId: '<x@y>', seen: true);
    expect(
      MailItem(account: 'a', head: head).markId,
      MailItem(account: 'b', head: other).markId,
    );
  });
}
