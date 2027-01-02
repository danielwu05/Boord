import '../record.dart';
import 'model.dart';

/// A mail account. Its password and its mail stay on each device.
class MailAccount extends Model {
  const MailAccount({
    required this.id,
    required this.address,
    required this.user,
    required this.host,
    this.port = 993,
    this.startTls = false,
  });

  factory MailAccount.fromRecord(Record r) => MailAccount(
    id: r.id,
    address: readText(r.fields['address']),
    user: readText(r.fields['user']),
    host: readText(r.fields['host']),
    port: readInt(r.fields['port'], or: 993, min: 1, max: 65535),
    startTls: r.fields['startTls'] == true,
  );

  static const typeName = 'mailAccount';

  @override
  final String id;
  final String address;

  /// The name to log in with, mostly the address.
  final String user;

  /// The IMAP server.
  final String host;
  final int port;

  /// Whether the connection starts without encryption and then turns it on. It
  /// is encrypted from the start otherwise, and never stays unencrypted.
  final bool startTls;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'address': address,
    'user': user,
    'host': host,
    'port': port,
    'startTls': startTls,
  };

  MailAccount copyWith({
    String? address,
    String? user,
    String? host,
    int? port,
    bool? startTls,
  }) => MailAccount(
    id: id,
    address: address ?? this.address,
    user: user ?? this.user,
    host: host ?? this.host,
    port: port ?? this.port,
    startTls: startTls ?? this.startTls,
  );
}

/// The tags of an email. They sync, unlike the email.
class MailMark extends Model {
  const MailMark({required this.id, this.subject = '', this.tags = const []});

  factory MailMark.fromRecord(Record r) => MailMark(
    id: r.id,
    subject: readText(r.fields['subject']),
    tags: readTexts(r.fields['tags']),
  );

  static const typeName = 'mailMark';

  /// Made from the id that the email itself has, so that it is the same on
  /// every device and in every account.
  @override
  final String id;

  /// For the history.
  final String subject;

  /// Ids of tags.
  final List<String> tags;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {'subject': subject, 'tags': tags};

  MailMark copyWith({String? subject, List<String>? tags}) => MailMark(
    id: id,
    subject: subject ?? this.subject,
    tags: tags ?? this.tags,
  );
}
