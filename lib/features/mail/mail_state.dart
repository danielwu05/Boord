import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/mail_cache.dart';
import '../../platform/mail_server.dart';
import '../../platform/secure_store.dart';
import '../../shell/lock_providers.dart';
import 'mail_content.dart';

@immutable
class MailState {
  const MailState({
    this.items = const [],
    this.found,
    this.problems = const {},
    this.locked = const {},
    this.busy = 0,
  });

  /// The inboxes of all accounts, the newest first.
  final List<MailItem> items;

  /// What the servers found. Null while nothing is searched there.
  final List<MailItem>? found;

  /// Why the last look at an account failed, by its id.
  final Map<String, String> problems;

  /// The ids of accounts that need their password on this device.
  final Set<String> locked;

  /// How many accounts are being looked at.
  final int busy;

  int get unread => items.where((item) => !item.head.seen).length;

  MailItem? byKey(String key) {
    for (final item in [...items, ...?found]) {
      if (item.key == key) return item;
    }
    return null;
  }

  MailState copyWith({
    List<MailItem>? items,
    List<MailItem>? Function()? found,
    Map<String, String>? problems,
    Set<String>? locked,
    int? busy,
  }) => MailState(
    items: items ?? this.items,
    found: found == null ? this.found : found(),
    problems: problems ?? this.problems,
    locked: locked ?? this.locked,
    busy: busy ?? this.busy,
  );
}

final mailProvider = NotifierProvider<MailBoxes, MailState>(MailBoxes.new);

/// The content of an email by its key, from this device or its server.
final mailContentProvider = FutureProvider.autoDispose
    .family<MailContent, String>((ref, key) async {
      final raw = await ref.read(mailProvider.notifier).content(key);
      return compute(parseMail, raw);
    });

class MailBoxes extends Notifier<MailState> {
  static const _every = Duration(minutes: 2);

  Timer? _timer;

  /// The last job of each account. They run one after the other, so that an old
  /// answer never undoes what the user did since.
  final _jobs = <String, Future<void>>{};
  DateTime? _lookedAt;

  MailCache get _cache => ref.read(mailCacheProvider);
  MailServer get _server => ref.read(mailServerProvider);
  SecureStore get _secrets => ref.read(secureStoreProvider);
  List<MailAccount> get _accounts => ref.read(mailAccountsProvider);

  static String _key(String account) => 'mail_$account';

  @override
  MailState build() {
    ref.onDispose(() => _timer?.cancel());
    ref.listen(mailAccountsProvider, (before, now) {
      if (before != null && before.length == now.length) return;
      _tidy();
      unawaited(check());
    });
    final cache = ref.watch(mailCacheProvider);
    try {
      cache.keepOnly({for (final account in _accounts) account.id});
      return MailState(items: cache.items());
    } catch (_) {
      return const MailState();
    }
  }

  /// Forgets accounts that are gone.
  void _tidy() {
    final ids = {for (final account in _accounts) account.id};
    _cache.keepOnly(ids);
    state = state.copyWith(
      items: _cache.items(),
      found: () => null,
      problems: {
        for (final MapEntry(:key, :value) in state.problems.entries)
          if (ids.contains(key)) key: value,
      },
      locked: state.locked.intersection(ids),
    );
  }

  /// For `FeatureModule.wake`.
  void wake() {
    if (_accounts.isEmpty) return;
    // Mail should come sooner than the app wakes its features.
    _timer ??= Timer.periodic(_every, (_) => unawaited(check()));
    final now = ref.read(clockProvider).now();
    final last = _lookedAt;
    if (last != null && now.difference(last).abs() < _every) return;
    unawaited(check());
  }

  Future<T> _inTurn<T>(String account, Future<T> Function() work) {
    final result = (_jobs[account] ?? Future<void>.value()).then((_) => work());
    _jobs[account] = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<MailLogin> _login(MailAccount account) async {
    final String? password;
    try {
      password = await _secrets.read(_key(account.id));
    } on SecureStoreException catch (error) {
      throw MailException(error.message);
    }
    if (password == null) {
      throw const MailException(
        'This device needs the password of this account.',
        isLogin: true,
      );
    }
    return _loginWith(account, password);
  }

  static MailLogin _loginWith(MailAccount account, String password) =>
      MailLogin(
        host: account.host,
        port: account.port,
        startTls: account.startTls,
        user: account.user,
        password: password,
      );

  /// Gets what is new in all accounts. Never throws.
  Future<void> check() async {
    _lookedAt = ref.read(clockProvider).now();
    await Future.wait(_accounts.map(_look));
  }

  Future<void> _look(MailAccount account) => _inTurn(account.id, () async {
    if (!ref.mounted) return;
    state = state.copyWith(busy: state.busy + 1);
    MailException? problem;
    try {
      final login = await _login(account);
      if (!ref.mounted) return;
      final uids = [
        for (final item in state.items)
          if (item.account == account.id) item.head.uid,
      ]..sort();
      final validity = _cache.validity(account.id);
      final news = await _server.look(
        login,
        validity: validity,
        // An inbox that was empty: everything in it is new.
        known: validity == null
            ? null
            : uids.isEmpty
            ? (1, 0)
            : (uids.first, uids.last),
      );
      if (!ref.mounted || !_accounts.any((a) => a.id == account.id)) return;
      _cache.update(account.id, news, ref.read(clockProvider).now());
      state = state.copyWith(items: _cache.items());
    } on MailException catch (error) {
      problem = error;
    } catch (error) {
      problem = MailException('The mail could not be stored. $error');
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          busy: state.busy - 1,
          problems: {
            for (final MapEntry(:key, :value) in state.problems.entries)
              if (key != account.id) key: value,
            account.id: ?problem?.message,
          },
          locked: problem?.isLogin ?? false
              ? {...state.locked, account.id}
              : state.locked.difference({account.id}),
        );
      }
    }
  });

  /// Adds [account], whose id is empty, once the login works. Throws a
  /// [MailException] otherwise.
  Future<void> add(MailAccount account, String password) async {
    await _server.check(_loginWith(account, password));
    if (_accounts.any((a) => a.address == account.address)) {
      throw const MailException('This account is there already.');
    }
    final repo = ref.read(mailAccountRepoProvider);
    final saved = repo.save(
      account,
      message: 'Added the mail account ${account.address}',
    );
    await _keepPassword(saved, password);
    wake();
    await _look(saved);
  }

  Future<void> _keepPassword(MailAccount account, String password) async {
    try {
      await _secrets.write(_key(account.id), password);
    } on SecureStoreException catch (error) {
      throw MailException('The password could not be stored. ${error.message}');
    }
  }

  /// Sets the password of [account] on this device, once it works.
  Future<void> setPassword(MailAccount account, String password) async {
    await _server.check(_loginWith(account, password));
    await _keepPassword(account, password);
    await _look(account);
  }

  /// Removes [account] from borrd on all devices. The mail stays on its server.
  Future<void> removeAccount(MailAccount account) async {
    ref
        .read(mailAccountRepoProvider)
        .delete(
          account.id,
          message: 'Removed the mail account ${account.address}',
        );
    try {
      await _secrets.write(_key(account.id), null);
    } on SecureStoreException {
      // Nothing uses it any more.
    }
  }

  MailAccount _account(String id) => _accounts.firstWhere(
    (account) => account.id == id,
    orElse: () => throw const MailException('This account is gone.'),
  );

  Future<T> _call<T>(
    String account,
    Future<T> Function(MailLogin login) work,
  ) => _inTurn(account, () async => work(await _login(_account(account))));

  /// The raw email. Throws a [MailException].
  Future<Uint8List> content(String key) async {
    final item = state.byKey(key);
    if (item == null) {
      throw const MailException('This email is no longer in the inbox.');
    }
    if (_cache.content(item) case final raw?) return raw;
    final raw = await _call(
      item.account,
      (login) => _server.read(login, item.head.uid),
    );
    if (ref.mounted && state.items.any((i) => i.key == key)) {
      try {
        _cache.keepContent(item, raw);
      } catch (_) {
        // It can be fetched again.
      }
    }
    return raw;
  }

  void _put(MailItem item) {
    List<MailItem> swap(List<MailItem> list) => [
      for (final old in list) old.key == item.key ? item : old,
    ];
    state = state.copyWith(
      items: swap(state.items),
      found: () => state.found == null ? null : swap(state.found!),
    );
    _cache.mark(item);
  }

  /// Shown at once, and taken back when the server does not agree. Then it
  /// throws a [MailException].
  Future<void> mark(String key, {bool? seen, bool? flagged}) async {
    final item = state.byKey(key);
    if (item == null) return;
    final now = item.withFlags(seen: seen, flagged: flagged);
    if (now.head.seen == item.head.seen &&
        now.head.flagged == item.head.flagged) {
      return;
    }
    _put(now);
    try {
      await _call(
        item.account,
        (login) =>
            _server.mark(login, item.head.uid, seen: seen, flagged: flagged),
      );
    } on MailException {
      if (ref.mounted && state.byKey(key) != null) _put(item);
      rethrow;
    }
  }

  /// Moves an email out of the inbox. Throws a [MailException].
  Future<void> move(String key, MailPlace place) async {
    final item = state.byKey(key);
    if (item == null) return;
    await _call(
      item.account,
      (login) => _server.move(login, item.head.uid, place),
    );
    if (!ref.mounted) return;
    _cache.remove(item);
    state = state.copyWith(
      items: [
        for (final old in state.items)
          if (old.key != key) old,
      ],
      found: () => state.found?.where((old) => old.key != key).toList(),
    );
  }

  /// Gets earlier mail of [accounts]. Gives how much came. Throws a
  /// [MailException] when it failed for one.
  Future<int> older(Iterable<String> accounts) async {
    final counts = await Future.wait([
      for (final account in accounts)
        _call(account, (login) async {
          final uids = [
            for (final item in state.items)
              if (item.account == account) item.head.uid,
          ]..sort();
          if (uids.isEmpty) return 0;
          final heads = await _server.older(login, uids.first);
          if (ref.mounted) _cache.addOlder(account, heads);
          return heads.length;
        }),
    ]);
    if (ref.mounted) state = state.copyWith(items: _cache.items());
    return counts.fold<int>(0, (sum, n) => sum + n);
  }

  /// Searches the whole inboxes of [accounts] on their servers, also in the
  /// text of the emails. Throws a [MailException] when it failed for one.
  Future<void> search(String text, Iterable<String> accounts) async {
    final found = await Future.wait([
      for (final account in accounts)
        _call(account, (login) async {
          final there = {
            for (final item in state.items)
              if (item.account == account) item.head.uid: item,
          };
          return [
            for (final head in await _server.search(login, text))
              there[head.uid] ?? MailItem(account: account, head: head),
          ];
        }),
    ]);
    if (!ref.mounted) return;
    state = state.copyWith(
      found: () =>
          found.expand((items) => items).toList()
            ..sort((a, b) => b.head.at.compareTo(a.head.at)),
    );
  }

  void endSearch() {
    if (state.found != null) state = state.copyWith(found: () => null);
  }

  /// Sets the tags of an email, on all devices.
  void setTags(MailItem item, List<String> tags) {
    final repo = ref.read(mailMarkRepoProvider);
    final base = repo.get(item.markId);
    final name = item.head.subject.isEmpty ? 'an email' : item.head.subject;
    if (tags.isEmpty) {
      if (base != null) {
        repo.delete(base.id, message: 'Removed the tags of "$name"');
      }
      return;
    }
    repo.save(
      (base ?? MailMark(id: item.markId)).copyWith(
        subject: item.head.subject,
        tags: tags,
      ),
      base: base,
      message: 'Tagged "$name"',
    );
  }
}
