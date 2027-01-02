import '../../core/day.dart';
import '../record.dart';
import 'model.dart';

/// An exam, and how reviews prepare for it.
class Exam extends Model {
  const Exam({
    required this.id,
    required this.name,
    required this.day,
    this.topics = const [],
    this.isOn = true,
    this.target = 95,
    this.extraPass = true,
  });

  factory Exam.fromRecord(Record r) => Exam(
    id: r.id,
    name: readText(r.fields['name']),
    day: readDayOrNull(r.fields['day']) ?? Day(1970, 1, 1),
    topics: readTexts(r.fields['topics']),
    isOn: r.fields['isOn'] != false,
    target: readInt(r.fields['target'], or: 95, min: 80, max: 98),
    extraPass: r.fields['extraPass'] != false,
  );

  static const typeName = 'exam';

  @override
  final String id;
  final String name;
  final Day day;

  /// Ids of the topics it covers. They may point to deleted ones.
  final List<String> topics;

  /// Whether exam mode is on: reviews of its [topics] come earlier, so that
  /// they are remembered best on [day].
  final bool isOn;

  /// The recall, in percent, that exam mode keeps every item above.
  final int target;

  /// Whether exam mode goes through everything once more in the last two days.
  final bool extraPass;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toFields() => {
    'name': name,
    'day': day.key,
    'topics': topics,
    'isOn': isOn,
    'target': target,
    'extraPass': extraPass,
  };

  Exam copyWith({
    String? name,
    Day? day,
    List<String>? topics,
    bool? isOn,
    int? target,
    bool? extraPass,
  }) => Exam(
    id: id,
    name: name ?? this.name,
    day: day ?? this.day,
    topics: topics ?? this.topics,
    isOn: isOn ?? this.isOn,
    target: target ?? this.target,
    extraPass: extraPass ?? this.extraPass,
  );
}
