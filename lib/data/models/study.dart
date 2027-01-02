import '../record.dart';
import 'model.dart';

/// Something to learn. Its flashcards are its deck.
class Topic extends Model {
  const Topic({
    required this.id,
    required this.name,
    this.notes = '',
    this.buildsOn = const [],
  });

  factory Topic.fromRecord(Record r) => Topic(
    id: r.id,
    name: readText(r.fields['name']),
    notes: readText(r.fields['notes']),
    buildsOn: readTexts(r.fields['buildsOn']),
  );

  static const typeName = 'topic';

  @override
  final String id;
  final String name;
  final String notes;

  /// Ids of the topics to know first.
  final List<String> buildsOn;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'name': name,
    'notes': notes,
    'buildsOn': buildsOn,
  };

  Topic copyWith({String? name, String? notes, List<String>? buildsOn}) =>
      Topic(
        id: id,
        name: name ?? this.name,
        notes: notes ?? this.notes,
        buildsOn: buildsOn ?? this.buildsOn,
      );
}

class Flashcard extends Model {
  const Flashcard({
    required this.id,
    required this.topicId,
    required this.front,
    required this.back,
    this.tags = const [],
  });

  factory Flashcard.fromRecord(Record r) => Flashcard(
    id: r.id,
    topicId: readText(r.fields['topicId']),
    front: readText(r.fields['front']),
    back: readText(r.fields['back']),
    tags: readTexts(r.fields['tags']),
  );

  static const typeName = 'card';

  @override
  final String id;
  final String topicId;
  final String front;
  final String back;

  /// Ids of its tags.
  final List<String> tags;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'topicId': topicId,
    'front': front,
    'back': back,
    'tags': tags,
  };

  Flashcard copyWith({
    String? topicId,
    String? front,
    String? back,
    List<String>? tags,
  }) => Flashcard(
    id: id,
    topicId: topicId ?? this.topicId,
    front: front ?? this.front,
    back: back ?? this.back,
    tags: tags ?? this.tags,
  );
}

class Tag extends Model {
  const Tag({required this.id, required this.name, this.color = 0x2f7de1});

  factory Tag.fromRecord(Record r) => Tag(
    id: r.id,
    name: readText(r.fields['name']),
    color:
        _rgb(r.fields['color']) ??
        firstTagColors[readInt(r.fields['colorIndex']) % firstTagColors.length],
  );

  static const typeName = 'tag';

  /// Each new tag starts with one of these, until the user picks another. Tags
  /// from before colours could be picked freely store a position in this list
  /// as `colorIndex`, so only add to the end.
  static const firstTagColors = [
    0x2f7de1,
    0xd9660b,
    0x2e9447,
    0xd6409f,
    0x8e5ce0,
    0x12918a,
    0xdc3d43,
    0xa87d00,
    0x9a6a45,
    0x7a7d85,
  ];

  static int? _rgb(Object? value) =>
      value is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)
      ? int.parse(value.substring(1), radix: 16)
      : null;

  @override
  final String id;
  final String name;

  /// Any colour, as `0xrrggbb`.
  final int color;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'name': name,
    'color': '#${color.toRadixString(16).padLeft(6, '0')}',
  };

  Tag copyWith({String? name, int? color}) =>
      Tag(id: id, name: name ?? this.name, color: color ?? this.color);
}

/// What a [Review] is about.
enum ItemKind { card, topic }

/// How the user tested themselves. [session] is a graded study session.
enum ReviewMethod { card, blurt, quiz, notes, rate, session }

/// One graded recall. Written once and never edited.
class Review extends Model {
  const Review({
    required this.id,
    required this.itemId,
    required this.kind,
    required this.grade,
    required this.at,
    this.answerMs,
    this.confidence,
    required this.method,
  });

  factory Review.fromRecord(Record r) {
    final kind = readEnum(ItemKind.values, r.fields['kind'], ItemKind.card);
    return Review(
      id: r.id,
      itemId: readText(r.fields['itemId']),
      kind: kind,
      grade: readInt(r.fields['grade']),
      at: readInstant(r.fields['at']),
      answerMs: readIntOrNull(r.fields['answerMs']),
      confidence: readIntOrNull(r.fields['confidence'], max: 100),
      method: readEnum(
        ReviewMethod.values,
        r.fields['method'],
        kind == ItemKind.card ? ReviewMethod.card : ReviewMethod.rate,
      ),
    );
  }

  static const typeName = 'review';

  @override
  final String id;

  /// The card or topic id.
  final String itemId;
  final ItemKind kind;

  /// 1 again, 2 hard, 3 good, 4 easy. Anything else is unreadable and does not
  /// count.
  final int grade;
  final DateTime at;
  final int? answerMs;

  /// How sure the user was before seeing the answer, 0 to 100. Null when they
  /// were not asked.
  final int? confidence;
  final ReviewMethod method;

  /// Whether the grade and time are usable for scheduling.
  bool get counts => grade >= 1 && grade <= 4 && at.millisecondsSinceEpoch > 0;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'itemId': itemId,
    'kind': kind.name,
    'grade': grade,
    'at': writeInstant(at),
    'answerMs': answerMs,
    'confidence': confidence,
    'method': method.name,
  };

  Review copyWith({
    String? itemId,
    ItemKind? kind,
    int? grade,
    DateTime? at,
    Object? answerMs = keep,
    Object? confidence = keep,
    ReviewMethod? method,
  }) => Review(
    id: id,
    itemId: itemId ?? this.itemId,
    kind: kind ?? this.kind,
    grade: grade ?? this.grade,
    at: at ?? this.at,
    answerMs: orKeep(answerMs, this.answerMs),
    confidence: orKeep(confidence, this.confidence),
    method: method ?? this.method,
  );
}

/// Time spent on a topic. When graded, a topic [Review] with
/// [ReviewMethod.session] is saved in the same commit.
class StudySession extends Model {
  const StudySession({
    required this.id,
    required this.topicId,
    required this.minutes,
    this.notes = '',
    required this.at,
    this.grade,
  });

  factory StudySession.fromRecord(Record r) {
    final grade = r.fields['grade'];
    return StudySession(
      id: r.id,
      topicId: readText(r.fields['topicId']),
      minutes: readInt(r.fields['minutes']),
      notes: readText(r.fields['notes']),
      at: readInstant(r.fields['at']),
      grade: grade is int && grade >= 1 && grade <= 4 ? grade : null,
    );
  }

  static const typeName = 'session';

  @override
  final String id;
  final String topicId;
  final int minutes;
  final String notes;
  final DateTime at;

  /// 1 to 4 as in [Review.grade], or null when not graded.
  final int? grade;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'topicId': topicId,
    'minutes': minutes,
    'notes': notes,
    'at': writeInstant(at),
    'grade': grade,
  };

  StudySession copyWith({
    String? topicId,
    int? minutes,
    String? notes,
    DateTime? at,
    Object? grade = keep,
  }) => StudySession(
    id: id,
    topicId: topicId ?? this.topicId,
    minutes: minutes ?? this.minutes,
    notes: notes ?? this.notes,
    at: at ?? this.at,
    grade: orKeep(grade, this.grade),
  );
}
