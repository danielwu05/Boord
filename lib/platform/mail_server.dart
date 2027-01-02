import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' hide MailException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How the app reaches mail servers.
final mailServerProvider = Provider<MailServer>((ref) => const ImapServer());

class MailLogin {
  const MailLogin({
    required this.host,
    required this.port,
    required this.startTls,
    required this.user,
    required this.password,
  });

  final String host, user, password;
  final int port;
  final bool startTls;
}

class MailException implements Exception {
  const MailException(this.message, {this.isLogin = false});

  /// A sentence that can be shown to the user.
  final String message;

  /// Whether the server refused the name or the password.
  final bool isLogin;

  @override
  String toString() => message;
}

/// An email without its content.
class MailHead {
  const MailHead({
    required this.uid,
    required this.at,
    this.messageId = '',
    this.sender = '',
    this.address = '',
    this.to = '',
    this.subject = '',
    this.seen = false,
    this.flagged = false,
    this.hasFiles = false,
  });

  /// What the server calls it. Newer ones are higher.
  final int uid;
  final DateTime at;

  /// The id that the sender gave it, or empty.
  final String messageId;
  final String sender, address, to, subject;
  final bool seen, flagged, hasFiles;
}

/// What an inbox is like now.
class MailNews {
  const MailNews({
    required this.validity,
    required this.isFresh,
    required this.added,
    this.flags = const {},
  });

  /// Changes when the server gave all emails new uids.
  final int validity;

  /// Whether what was known before no longer counts.
  final bool isFresh;
  final List<MailHead> added;

  /// Of the emails that were known: whether each is seen and flagged. Those
  /// that are missing are gone.
  final Map<int, (bool seen, bool flagged)> flags;
}

enum MailPlace { archive, trash }

/// Every call throws a [MailException] when it fails.
abstract class MailServer {
  /// Throws unless the login works.
  Future<void> check(MailLogin login);

  /// What is new since [validity] and [known], the lowest and the highest uid
  /// there are, or the newest [most] emails.
  Future<MailNews> look(
    MailLogin login, {
    int? validity,
    (int, int)? known,
    int most = 200,
  });

  /// Emails from before [uid], the newest first.
  Future<List<MailHead>> older(MailLogin login, int uid, {int most = 200});

  /// Emails with [text] anywhere in them, the newest first.
  Future<List<MailHead>> search(MailLogin login, String text, {int most = 100});

  /// The whole email, as it was sent. That does not mark it as read.
  Future<Uint8List> read(MailLogin login, int uid);

  Future<void> mark(MailLogin login, int uid, {bool? seen, bool? flagged});

  /// Moves an email out of the inbox.
  Future<void> move(MailLogin login, int uid, MailPlace place);
}

class ImapServer implements MailServer {
  const ImapServer();

  static const _wait = Duration(seconds: 30);

  static const _head =
      '(UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS '
      '(FROM TO SUBJECT DATE MESSAGE-ID CONTENT-TYPE)])';

  Future<T> _with<T>(
    MailLogin login,
    Future<T> Function(ImapClient client, Mailbox inbox) work,
  ) async {
    final client = ImapClient(
      defaultResponseTimeout: _wait,
      defaultWriteTimeout: _wait,
    );
    try {
      await client.connectToServer(
        login.host,
        login.port,
        isSecure: !login.startTls,
      );
      // Throws when the server has no encryption, before the password is sent.
      if (login.startTls) await client.startTls();
      try {
        await client.login(login.user, login.password);
      } on ImapException catch (error) {
        throw MailException(
          'The server refused the login: ${_short(error.message)}',
          isLogin: true,
        );
      }
      final inbox = await client.selectInbox();
      return await work(client, inbox);
    } on MailException {
      rethrow;
    } on HandshakeException {
      throw MailException(
        'No safe connection to ${login.host} was possible. Is the port right?',
      );
    } on SocketException {
      throw MailException('${login.host} cannot be reached.');
    } on TimeoutException {
      throw MailException('${login.host} did not answer in time.');
    } on ImapException catch (error) {
      throw MailException('The mail server said: ${_short(error.message)}');
    } catch (_) {
      throw const MailException('The answer of the mail server was unclear.');
    } finally {
      try {
        await client.disconnect();
      } catch (_) {
        // It is gone either way.
      }
    }
  }

  static String _short(String? text) {
    final line = (text ?? 'an error')
        // Codes for programs, such as `[AUTHENTICATIONFAILED]`.
        .replaceAll(RegExp(r'\[[A-Z-]+[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return line.length > 160 ? '${line.substring(0, 160)}…' : line;
  }

  @override
  Future<void> check(MailLogin login) => _with(login, (_, _) async {});

  @override
  Future<MailNews> look(
    MailLogin login, {
    int? validity,
    (int, int)? known,
    int most = 200,
  }) => _with(login, (client, inbox) async {
    final now = inbox.uidValidity ?? 0;
    final count = inbox.messagesExists;
    if (validity != now || known == null) {
      return MailNews(
        validity: now,
        isFresh: true,
        added: count == 0
            ? const []
            : _heads(
                await client.fetchMessages(
                  MessageSequence.fromRange(
                    count > most ? count - most + 1 : 1,
                    count,
                  ),
                  _head,
                ),
              ),
      );
    }
    final (lowest, highest) = known;
    if (count == 0) {
      return MailNews(validity: now, isFresh: false, added: const []);
    }
    final flags = await client.uidFetchMessagesByCriteria(
      '$lowest:$highest (UID FLAGS)',
      responseTimeout: _wait,
    );
    // A server answers with the last email when there is none after that.
    final added = await client.uidFetchMessagesByCriteria(
      '${highest + 1}:* $_head',
      responseTimeout: _wait,
    );
    return MailNews(
      validity: now,
      isFresh: false,
      added: [
        for (final head in _heads(added))
          if (head.uid > highest) head,
      ],
      flags: {
        for (final message in flags.messages)
          ?message.uid: (message.isSeen, message.isFlagged),
      },
    );
  });

  @override
  Future<List<MailHead>> older(MailLogin login, int uid, {int most = 200}) =>
      uid <= 1
      ? Future.value(const [])
      : _with(
          login,
          (client, _) => _found(client, 'UID 1:${uid - 1}', most: most),
        );

  @override
  Future<List<MailHead>> search(
    MailLogin login,
    String text, {
    int most = 100,
  }) => _with(login, (client, _) {
    final safe = text.replaceAll(RegExp(r'[\x00-\x1f"\\]'), ' ').trim();
    if (safe.isEmpty) return Future.value(const []);
    final plain = safe.codeUnits.every((c) => c < 128);
    return _found(
      client,
      '${plain ? '' : 'CHARSET UTF-8 '}TEXT "$safe"',
      most: most,
    );
  });

  Future<List<MailHead>> _found(
    ImapClient client,
    String what, {
    required int most,
  }) async {
    final found = await client.uidSearchMessages(
      searchCriteria: what,
      responseTimeout: _wait,
    );
    final uids = [...?found.matchingSequence?.toList()]..sort();
    if (uids.isEmpty) return const [];
    final last = uids.length > most ? uids.sublist(uids.length - most) : uids;
    return _heads(
      await client.uidFetchMessages(
        MessageSequence.fromIds(last, isUid: true),
        _head,
        responseTimeout: _wait,
      ),
    )..sort((a, b) => b.uid - a.uid);
  }

  static List<MailHead> _heads(FetchImapResult result) => [
    for (final message in result.messages)
      if (message.uid case final uid?) _headOf(message, uid),
  ];

  static MailHead _headOf(MimeMessage message, int uid) {
    T? tried<T>(T? Function() read) {
      try {
        return read();
      } catch (_) {
        return null; // Anyone can send broken headers.
      }
    }

    final from = tried(() => message.from?.firstOrNull);
    final name = from?.personalName?.trim() ?? '';
    return MailHead(
      uid: uid,
      at:
          tried(() => _serverDate(message.internalDate)) ??
          tried(message.decodeDate) ??
          DateTime.utc(1970),
      messageId:
          tried(() => message.getHeaderValue('message-id'))?.trim() ?? '',
      sender: name.isEmpty ? from?.email ?? '' : name,
      address: from?.email ?? '',
      to: tried(() => message.to?.map((a) => a.email).join(', ')) ?? '',
      subject: tried(message.decodeSubject)?.trim() ?? '',
      seen: message.isSeen,
      flagged: message.isFlagged,
      hasFiles:
          tried(() => message.getHeaderValue('content-type'))
              ?.toLowerCase()
              .contains('multipart/mixed') ??
          false,
    );
  }

  /// Such as `17-Jul-2026 02:44:25 -0700`. When an email arrived is harder to
  /// fake than when it says it was sent.
  static DateTime? _serverDate(String? text) {
    final m = RegExp(
      r'^\s?(\d{1,2})-(\w{3})-(\d{4}) (\d\d):(\d\d):(\d\d) ([+-])(\d\d)(\d\d)$',
    ).firstMatch(text ?? '');
    if (m == null) return null;
    final month =
        'janfebmaraprmayjunjulaugsepoctnovdec'.indexOf(m[2]!.toLowerCase()) ~/
            3 +
        1;
    final away = Duration(hours: int.parse(m[8]!), minutes: int.parse(m[9]!));
    final time = DateTime.utc(
      int.parse(m[3]!),
      month,
      int.parse(m[1]!),
      int.parse(m[4]!),
      int.parse(m[5]!),
      int.parse(m[6]!),
    );
    return m[7] == '+' ? time.subtract(away) : time.add(away);
  }

  @override
  Future<Uint8List> read(MailLogin login, int uid) =>
      _with(login, (client, _) async {
        final result = await client.uidFetchMessage(
          uid,
          '(UID BODY.PEEK[])',
          responseTimeout: const Duration(minutes: 3),
        );
        final data = result.messages.firstOrNull?.mimeData;
        return switch (data) {
          BinaryMimeData(:final data) => data,
          final TextMimeData data => Uint8List.fromList(
            data.text.codeUnits.map((c) => c & 0xff).toList(),
          ),
          _ => throw const MailException('This email is no longer there.'),
        };
      });

  @override
  Future<void> mark(MailLogin login, int uid, {bool? seen, bool? flagged}) =>
      _with(login, (client, _) async {
        for (final (flag, on) in [
          (MessageFlags.seen, seen),
          (MessageFlags.flagged, flagged),
        ]) {
          if (on == null) continue;
          await client.uidStore(MessageSequence.fromId(uid, isUid: true), [
            flag,
          ], action: on ? StoreAction.add : StoreAction.remove);
        }
      });

  @override
  Future<void> move(MailLogin login, int uid, MailPlace place) =>
      _with(login, (client, _) async {
        final boxes = await client.listMailboxes(recursive: true);
        Mailbox? find(bool Function(Mailbox box) test, Set<String> names) =>
            boxes.where(test).firstOrNull ??
            boxes
                .where((box) => names.contains(box.name.toLowerCase()))
                .firstOrNull;
        final target = switch (place) {
          MailPlace.trash => find((box) => box.isTrash, const {
            'trash',
            'deleted items',
            'deleted messages',
            'deleted',
          }),
          // At Gmail, what is in no other folder is archived.
          MailPlace.archive =>
            find((box) => box.isArchive, const {'archive', 'archives'}) ??
                boxes.where((box) => box.hasFlag(MailboxFlag.all)).firstOrNull,
        };
        if (target == null) {
          throw MailException(
            place == MailPlace.trash
                ? 'This account has no folder for deleted mail.'
                : 'This account has no folder called Archive.',
          );
        }
        final which = MessageSequence.fromId(uid, isUid: true);
        if (client.serverInfo.supports('MOVE')) {
          await client.uidMove(which, targetMailbox: target);
          return;
        }
        await client.uidCopy(which, targetMailbox: target);
        await client.uidMarkDeleted(which);
        // Without this command, others that are marked would go too.
        if (client.serverInfo.supportsUidPlus) await client.uidExpunge(which);
      });
}

/// For tests: the inboxes by user, each with the emails and their contents.
class FakeMailServer implements MailServer {
  final inboxes = <String, Map<int, (MailHead, Uint8List)>>{};
  final passwords = <String, String>{};
  final moved = <(String, int, MailPlace)>[];

  /// Thrown by every call while it is set.
  MailException? problem;
  int looks = 0;

  Map<int, (MailHead, Uint8List)> _open(MailLogin login) {
    if (problem case final problem?) throw problem;
    if (passwords[login.user] != login.password) {
      throw const MailException('Wrong password.', isLogin: true);
    }
    return inboxes.putIfAbsent(login.user, () => {});
  }

  @override
  Future<void> check(MailLogin login) async => _open(login);

  @override
  Future<MailNews> look(
    MailLogin login, {
    int? validity,
    (int, int)? known,
    int most = 200,
  }) async {
    looks++;
    final box = _open(login);
    final all = [for (final (head, _) in box.values) head];
    final highest = validity == 1 ? known?.$2 : null;
    return MailNews(
      validity: 1,
      isFresh: highest == null,
      added: [
        for (final head in all)
          if (highest == null || head.uid > highest) head,
      ],
      flags: {for (final head in all) head.uid: (head.seen, head.flagged)},
    );
  }

  @override
  Future<List<MailHead>> older(
    MailLogin login,
    int uid, {
    int most = 200,
  }) async => [
    for (final (head, _) in _open(login).values)
      if (head.uid < uid) head,
  ];

  @override
  Future<List<MailHead>> search(
    MailLogin login,
    String text, {
    int most = 100,
  }) async => [
    for (final (head, raw) in _open(login).values)
      if (String.fromCharCodes(raw).contains(text)) head,
  ];

  @override
  Future<Uint8List> read(MailLogin login, int uid) async =>
      _open(login)[uid]!.$2;

  @override
  Future<void> mark(
    MailLogin login,
    int uid, {
    bool? seen,
    bool? flagged,
  }) async {
    final box = _open(login);
    final (head, raw) = box[uid]!;
    box[uid] = (
      MailHead(
        uid: uid,
        at: head.at,
        messageId: head.messageId,
        sender: head.sender,
        address: head.address,
        to: head.to,
        subject: head.subject,
        seen: seen ?? head.seen,
        flagged: flagged ?? head.flagged,
        hasFiles: head.hasFiles,
      ),
      raw,
    );
  }

  @override
  Future<void> move(MailLogin login, int uid, MailPlace place) async {
    _open(login).remove(uid);
    moved.add((login.user, uid, place));
  }
}
