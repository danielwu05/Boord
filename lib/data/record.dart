/// The current value of one stored item, derived from the commit history.
class Record {
  const Record({
    required this.type,
    required this.id,
    required this.fields,
    this.deleted = false,
  });

  final String type;
  final String id;

  /// JSON values only: null, bool, num, String, List and Map.
  final Map<String, Object?> fields;
  final bool deleted;
}

/// One edit to one record, to be written as part of a commit.
class Change {
  const Change.set(this.type, this.id, this.fields) : isDelete = false;

  const Change.delete(this.type, this.id)
      : fields = const {},
        isDelete = true;

  final String type;
  final String id;
  final Map<String, Object?> fields;
  final bool isDelete;
}
