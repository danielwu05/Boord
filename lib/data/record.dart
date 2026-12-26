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
  const Change.set(this.type, this.id, this.fields, {this.seen = const {}})
    : isDelete = false;

  const Change.delete(this.type, this.id)
    : fields = const {},
      seen = const {},
      isDelete = true;

  final String type;
  final String id;
  final Map<String, Object?> fields;

  /// The values the editor started from, for any of [fields]; null for a field
  /// that had none. JSON values only.
  ///
  /// It matters for the long texts that can conflict: only versions equal to
  /// the seen value are replaced, so a text that arrived while the user was
  /// typing is kept as a conflict. Null and an empty text are the same here, and
  /// match whatever a deleted record held. Without a seen value, all versions
  /// are replaced. It is not stored.
  final Map<String, Object?> seen;
  final bool isDelete;
}
