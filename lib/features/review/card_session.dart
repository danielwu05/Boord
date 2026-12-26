/// One appearance of a card in a session.
class CardStop {
  CardStop(this.cardId);

  final String cardId;

  /// The last grade given here, or null while it has none.
  int? grade;

  /// Whether the answer is shown. It stays so when the user looks at another
  /// card first, until this one is graded.
  bool isRevealed = false;

  /// How long the answer took, and how sure the user was of it, if known.
  int? answerMs, confidence;

  void reveal({int? answerMs, int? confidence}) {
    isRevealed = true;
    this.answerMs = answerMs;
    this.confidence = confidence;
  }

  void _hide() {
    isRevealed = false;
    answerMs = confidence = null;
  }
}

/// The path through the cards of one review session.
///
/// It only remembers what was shown. What is left always comes from the queue,
/// as the ids that are `ready` now, so nothing is lost when a session ends
/// early. A card has at most one stop without a grade.
class CardSession {
  final _stops = <CardStop>[];
  int _at = 0;

  /// Null when nothing is ready.
  CardStop? get current => _at < _stops.length ? _stops[_at] : null;

  /// The place of [current], from 1.
  int get number => _at + 1;

  int total(List<String> ready) {
    final open = _openIds;
    return _stops.length + ready.where((id) => !open.contains(id)).length;
  }

  /// Follows changes in the queue: forgets cards that no longer exist, and
  /// shows the next one if none is shown.
  void update(List<String> ready, bool Function(String cardId) exists) {
    for (var i = _stops.length - 1; i >= 0; i--) {
      if (exists(_stops[i].cardId)) continue;
      _stops.removeAt(i);
      if (i < _at) _at--;
    }
    if (current != null) return;
    final open = _openIds;
    for (final id in ready) {
      if (open.contains(id)) continue;
      _stops.add(CardStop(id));
      return;
    }
    // Only cards that were passed over are left.
    for (final stop in _stops) {
      if (stop.grade != null || !ready.contains(stop.cardId)) continue;
      _stops
        ..remove(stop)
        ..add(stop);
      _at = _stops.length - 1;
      return;
    }
  }

  bool get canGoBack => _at > 0;

  void back() {
    if (canGoBack) _at--;
  }

  bool canGoOn(List<String> ready) {
    final now = current;
    return now != null &&
        (now.grade != null ||
            _at < _stops.length - 1 ||
            ready.any((id) => id != now.cardId));
  }

  /// Leaves [current] as it is. Call [update] afterwards.
  void goOn() {
    if (current != null) _at++;
  }

  /// Grades [current] and moves to the next card without a grade. Call
  /// [update] afterwards.
  void grade(int grade) {
    current!
      ..grade = grade
      .._hide();
    do {
      _at++;
    } while (current?.grade != null);
  }

  Set<String> get _openIds => {
    for (final stop in _stops)
      if (stop.grade == null) stop.cardId,
  };
}
