import 'dart:convert';
import 'dart:typed_data';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/mail/account_dialog.dart';
import 'package:borrd/features/mail/mail_content.dart';
import 'package:borrd/features/mail/mail_list.dart';
import 'package:borrd/features/mail/mail_module.dart';
import 'package:borrd/features/mail/mail_state.dart';
import 'package:borrd/features/mail/mail_view.dart';
import 'package:borrd/platform/mail_cache.dart';
import 'package:borrd/platform/mail_server.dart';
import 'package:borrd/platform/secure_store.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';

void main() {
  late FakeClock clock;
  late Store store;
  late MailCache cache;
  late FakeMailServer server;
  late FakeSecureStore secrets;
  late ProviderContainer app;
  late bool hasApp;

  setUp(() {
    hasApp = false;
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    cache = MailCache.memory();
    addTearDown(store.close);
    addTearDown(cache.close);
    server = FakeMailServer();
    secrets = FakeSecureStore();
  });

  void put(
    String user,
    int uid,
    String subject, {
    String from = 'Marta',
    String text = 'Hello',
    Duration ago = Duration.zero,
  }) {
    final raw = 'Subject: $subject\r\nContent-Type: text/plain\r\n\r\n$text';
    server.passwords[user] = 'pw';
    server.inboxes.putIfAbsent(user, () => {})[uid] = (
      MailHead(
        uid: uid,
        at: testTime.toUtc().subtract(ago),
        messageId: '<$user$uid>',
        sender: from,
        address: '${from.toLowerCase()}@example.org',
        subject: subject,
      ),
      Uint8List.fromList(utf8.encode(raw)),
    );
  }

  List<Override> base() => [
    storeProvider.overrideWithValue(store),
    clockProvider.overrideWithValue(clock),
  ];

  List<Override> mailOverrides() => [
    mailCacheProvider.overrideWithValue(cache),
    mailServerProvider.overrideWithValue(server),
    secureStoreProvider.overrideWithValue(secrets),
  ];

  /// The state alone, with the accounts of [users].
  Future<MailBoxes> boxes(List<String> users) async {
    app = ProviderContainer(overrides: [...base(), ...mailOverrides()]);
    hasApp = true;
    addTearDown(app.dispose);
    app.listen(mailProvider, (_, _) {});
    final mail = app.read(mailProvider.notifier);
    for (final user in users) {
      server.passwords[user] = 'pw';
      await mail.add(
        MailAccount(id: '', address: user, user: user, host: 'h'),
        'pw',
      );
    }
    return mail;
  }

  List<String> subjects() => [
    for (final item in app.read(mailProvider).items) item.head.subject,
  ];

  group('the state', () {
    test('joins the inboxes of all accounts, the newest first', () async {
      put('a@x.com', 1, 'old', ago: const Duration(hours: 5));
      put('b@y.org', 1, 'middle', ago: const Duration(hours: 2));
      put('a@x.com', 2, 'new');
      await boxes(['a@x.com', 'b@y.org']);
      expect(subjects(), ['new', 'middle', 'old']);
      expect(secrets.values.values, ['pw', 'pw']);
      expect(
        '${[for (final a in app.read(mailAccountsProvider)) a.toFields()]}',
        isNot(contains('pw')),
        reason: 'the password never gets into what is synced',
      );
    });

    test('a wrong password adds nothing', () async {
      final mail = await boxes([]);
      server.passwords['a@x.com'] = 'pw';
      await expectLater(
        mail.add(
          const MailAccount(
            id: '',
            address: 'a@x.com',
            user: 'a@x.com',
            host: 'h',
          ),
          'no',
        ),
        throwsA(isA<MailException>()),
      );
      expect(app.read(mailAccountsProvider), isEmpty);
      expect(secrets.values, isEmpty);
    });

    test('only mail that came later is announced, until it is read', () async {
      put('a@x.com', 1, 'there before');
      final mail = await boxes(['a@x.com']);
      final notices = Provider(
        (ref) => const MailModule().notices(ref, ref.watch(todayProvider)),
      );
      expect(app.read(notices), isEmpty);
      put('a@x.com', 2, 'just in');
      await mail.check();
      expect(app.read(notices).single.text, 'just in');
      await mail.mark(
        app.read(mailProvider).items.firstWhere((i) => i.head.uid == 2).key,
        seen: true,
      );
      expect(app.read(notices), isEmpty);
    });

    test('a mark that the server refuses is taken back', () async {
      put('a@x.com', 1, 'x');
      final mail = await boxes(['a@x.com']);
      final key = app.read(mailProvider).items.single.key;
      server.problem = const MailException('No connection.');
      final marked = mail.mark(key, flagged: true);
      expect(app.read(mailProvider).items.single.head.flagged, isTrue);
      await expectLater(marked, throwsA(isA<MailException>()));
      expect(app.read(mailProvider).items.single.head.flagged, isFalse);
      await expectLater(
        mail.move(key, MailPlace.trash),
        throwsA(isA<MailException>()),
      );
      expect(subjects(), ['x']);
    });

    test('one account that fails leaves the others alone', () async {
      put('a@x.com', 1, 'a');
      put('b@y.org', 1, 'b');
      final mail = await boxes(['a@x.com', 'b@y.org']);
      server.passwords['a@x.com'] = 'changed';
      put('b@y.org', 2, 'b2');
      await mail.check();
      final state = app.read(mailProvider);
      final a = app
          .read(mailAccountsProvider)
          .singleWhere((x) => x.address == 'a@x.com');
      expect(state.locked, {a.id});
      expect(state.problems.keys, [a.id]);
      expect(state.busy, 0);
      expect(subjects(), containsAll(['a', 'b', 'b2']));
    });

    test('removing an account removes its mail and password', () async {
      put('a@x.com', 1, 'a');
      put('b@y.org', 1, 'b');
      final mail = await boxes(['a@x.com', 'b@y.org']);
      await mail.removeAccount(
        app
            .read(mailAccountsProvider)
            .singleWhere((x) => x.address == 'a@x.com'),
      );
      await pumpEventQueue();
      expect(subjects(), ['b']);
      expect(secrets.values, hasLength(1));
      expect(server.inboxes['a@x.com'], hasLength(1));
    });

    test('a read email opens without the server', () async {
      put('a@x.com', 1, 'a');
      final mail = await boxes(['a@x.com']);
      final key = app.read(mailProvider).items.single.key;
      final raw = await mail.content(key);
      server.problem = const MailException('No connection.');
      expect(await mail.content(key), raw);
    });

    test('the server is searched also in the text', () async {
      put('a@x.com', 1, 'a', text: 'about penguins');
      put('a@x.com', 2, 'b');
      final mail = await boxes(['a@x.com']);
      await mail.search('penguins', [app.read(mailAccountsProvider).single.id]);
      expect(app.read(mailProvider).found!.single.head.subject, 'a');
      mail.endSearch();
      expect(app.read(mailProvider).found, isNull);
    });
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = desktop,
    MailContent? content,
  }) async {
    if (hasApp) app.dispose(); // Its timer would outlast the test.
    await pumpAt(
      tester,
      appPage('mail'),
      size: size,
      store: store,
      clock: clock,
      overrides: [
        ...mailOverrides(),
        mailContentProvider.overrideWith((ref, key) async {
          await ref.read(mailProvider.notifier).content(key);
          return content ?? const MailContent(text: 'Hello');
        }),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> withMail() async {
    put('a@x.com', 1, 'Invoice', from: 'Power');
    put('b@y.org', 1, 'Dinner');
    await boxes(['a@x.com', 'b@y.org']);
  }

  testWidgets('an account is added on the page', (tester) async {
    put('ana@example.com', 1, 'Welcome');
    await open(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    final inputs = find.byType(EditableText);
    await tester.enterText(inputs.at(0), 'ana@example.com');
    await tester.enterText(inputs.at(1), 'pw');
    await tester.tap(find.text('Add the account'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
    final saved = ProviderScope.containerOf(
      tester.element(find.byType(MailRow)),
      listen: false,
    ).read(mailAccountsProvider).single;
    expect(saved.host, 'imap.example.com');
  });

  testWidgets('opening an email shows and reads it', (tester) async {
    await withMail();
    await open(tester);
    await tester.tap(find.text('Invoice'));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(server.inboxes['a@x.com']![1]!.$1.seen, isTrue);
    expect(server.inboxes['b@y.org']![1]!.$1.seen, isFalse);

    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(server.moved.single, ('a@x.com', 1, MailPlace.archive));
    expect(find.byType(MailRow), findsOneWidget);
    expect(find.text('Choose an email.'), findsOneWidget);
  });

  testWidgets('accounts, tags and text filter the list', (tester) async {
    await withMail();
    final tag = app
        .read(tagRepoProvider)
        .save(
          const Tag(id: '', name: 'Bills', color: 0xff00aa00),
          message: 'm',
        );
    app.read(mailProvider.notifier).setTags(
      app
          .read(mailProvider)
          .items
          .singleWhere((i) => i.head.subject == 'Invoice'),
      [tag.id],
    );
    await open(tester);
    Finder pill(String text) => find.widgetWithText(TagPill, text);
    await tester.tap(pill('Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Invoice'), findsOneWidget);
    expect(find.text('Dinner'), findsNothing);
    await tester.tap(pill('Bills'));
    await tester.tap(pill('b@y.org'));
    await tester.pumpAndSettle();
    expect(find.text('Invoice'), findsNothing);
    expect(find.text('Dinner'), findsOneWidget);
    await tester.tap(pill('b@y.org'));
    await tester.enterText(find.byType(EditableText).first, 'power');
    await tester.pumpAndSettle();
    expect(find.text('Invoice'), findsOneWidget);
    expect(find.text('Dinner'), findsNothing);
  });

  testWidgets('an email becomes an event on the day it names', (tester) async {
    await withMail();
    await open(
      tester,
      content: const MailContent(text: 'We meet on 12 January 2027 at 10:30.'),
    );
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Btn, 'Event'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Btn, 'Add event'));
    await tester.pumpAndSettle();
    final event = ProviderScope.containerOf(
      tester.element(find.byType(MailView)),
      listen: false,
    ).read(calEventsProvider).single;
    expect(event.title, 'Dinner');
    expect(event.start, DateTime(2027, 1, 12, 10, 30).toUtc());
    expect(event.end, DateTime(2027, 1, 12, 11, 30).toUtc());
  });

  testWidgets('pictures from the internet wait for a button', (tester) async {
    await withMail();
    await open(
      tester,
      content: const MailContent(
        html: '<p>Hi there</p><img src="https://example.com/p.gif">',
      ),
    );
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Show pictures'), findsOneWidget);
  });

  testWidgets('a phone shows the email over the page', (tester) async {
    await withMail();
    await open(tester, size: phone);
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    expect(find.byType(MailView), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back to the inbox'));
    await tester.pumpAndSettle();
    expect(find.byType(MailView), findsNothing);
  });

  testWidgets('everything fits', (tester) async {
    put(
      'a.very.long.address@department.university.example.com',
      1,
      'A long subject that goes on and on about a great many things',
      from: 'Someone with a long name',
    );
    put('b@y.org', 1, 'Dinner');
    await boxes([
      'a.very.long.address@department.university.example.com',
      'b@y.org',
    ]);
    final shown = ProviderContainer(
      overrides: [
        ...base(),
        ...mailOverrides(),
        mailContentProvider.overrideWith(
          (ref, key) async => MailContent(
            html:
                '<table width="900"><tr><td>One</td><td>Two</td></tr></table>'
                '<img src="https://example.com/p.gif">',
            files: [MailFile('${'long ' * 12}name.pdf', Uint8List(2000))],
          ),
        ),
      ],
    );
    addTearDown(shown.dispose);
    useStore(store, clock: clock);
    final key = app.read(mailProvider).items.last.key;
    app.dispose();
    await expectNoOverflowEverywhere(
      tester,
      (_) =>
          UncontrolledProviderScope(container: shown, child: appPage('mail')),
    );
    await expectNoOverflowEverywhere(
      tester,
      (_) => UncontrolledProviderScope(
        container: shown,
        child: MailView(key: ValueKey(key), mail: key, onClose: () {}),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    shown.dispose();
    await tester.pump();
  });

  test('servers are guessed from the address', () {
    expect(serverFor('a@gmail.com'), 'imap.gmail.com');
    expect(serverFor('a@Yahoo.co.uk'), 'imap.mail.yahoo.com');
    expect(serverFor('a@uni.example.org'), 'imap.uni.example.org');
    expect(serverFor('a@'), '');
    expect(passwordHint('a@gmail.com'), contains('app password'));
    expect(passwordHint('a@uni.example.org'), isNull);
  });
}
