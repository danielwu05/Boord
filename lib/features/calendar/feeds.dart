import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/calendar_files/ics.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../platform/web.dart';

/// The start of the ids of events from subscribed calendars. They are not in
/// the store.
const _prefix = 'feed:';

bool isFromFeed(CalEvent event) => event.id.startsWith(_prefix);

/// The subscription that [event] comes from.
String feedOf(CalEvent event) => event.id.split(':')[1];

/// How far back and ahead repeating events of files are worked out.
const repeatReach = Duration(days: 370);

/// What a device knows of one subscription.
@immutable
class FeedState {
  const FeedState({
    this.events = const [],
    this.at,
    this.problem,
    this.isLoading = false,
  });

  /// Without tags, which the subscription has.
  final List<CalEvent> events;

  /// When it was last downloaded.
  final DateTime? at;

  /// Why the last try failed.
  final String? problem;
  final bool isLoading;

  FeedState copyWith({
    List<CalEvent>? events,
    DateTime? at,
    String? Function()? problem,
    bool? isLoading,
  }) => FeedState(
    events: events ?? this.events,
    at: at ?? this.at,
    problem: problem == null ? this.problem : problem(),
    isLoading: isLoading ?? this.isLoading,
  );
}

/// By the id of the subscription.
final feedStatesProvider = NotifierProvider<FeedStates, Map<String, FeedState>>(
  FeedStates.new,
);

/// The events of the subscriptions that are shown, by start.
final feedEventsProvider = Provider<List<CalEvent>>((ref) {
  final states = ref.watch(feedStatesProvider);
  final events = <CalEvent>[
    for (final feed in ref.watch(calFeedsProvider))
      if (feed.isOn)
        for (final event in states[feed.id]?.events ?? const <CalEvent>[])
          feed.tags.isEmpty ? event : event.copyWith(tags: feed.tags),
  ];
  return List.unmodifiable(events..sort(RecordTypes.calEvent.compare));
});

/// The user's own events, and those of subscriptions.
final allEventsProvider = Provider<List<CalEvent>>((ref) {
  final own = ref.watch(calEventsProvider);
  final others = ref.watch(feedEventsProvider);
  if (others.isEmpty) return own;
  return List.unmodifiable(
    <CalEvent>[...own, ...others]..sort(RecordTypes.calEvent.compare),
  );
});

/// The address to ask for a link that the user gave, or null when it is none.
Uri? feedUrl(String text) {
  final url = Uri.tryParse(
    text.trim().replaceFirst(
      RegExp('^webcals?:', caseSensitive: false),
      'https:',
    ),
  );
  return url != null &&
          (url.isScheme('https') || url.isScheme('http')) &&
          url.host.isNotEmpty
      ? url
      : null;
}

class FeedStates extends Notifier<Map<String, FeedState>> {
  static const _every = Duration(hours: 6);

  /// Long calendars are read in the background.
  static const _long = 200000;

  static String _key(String id) => 'feed:$id';

  @override
  Map<String, FeedState> build() {
    final store = ref.watch(storeProvider);
    for (final feed in ref.read(calFeedsProvider)) {
      if (store.deviceValue(_key(feed.id)) case final stored?) {
        unawaited(Future(() => _load(feed.id, stored)));
      }
    }
    return const {};
  }

  void _set(String id, FeedState Function(FeedState state) change) {
    if (!ref.mounted) return;
    state = {...state, id: change(state[id] ?? const FeedState())};
  }

  /// Shows what was downloaded before.
  Future<void> _load(String id, String stored) async {
    try {
      final map = jsonDecode(stored) as Map;
      final events = await _read(id, map['text'] as String);
      _set(
        id,
        (state) => state.copyWith(
          events: events,
          at: DateTime.parse(map['at'] as String),
        ),
      );
    } catch (_) {
      // It is downloaded again.
    }
  }

  Future<List<CalEvent>?> _read(String id, String text) async {
    final now = ref.read(clockProvider).now();
    final work = (id, text, now);
    return text.length < _long ? _parse(work) : await compute(_parse, work);
  }

  /// Downloads the calendars whose copy is old, or [all] of them.
  Future<void> refresh({bool all = false}) => Future.wait([
    for (final feed in ref.read(calFeedsProvider))
      if (feed.isOn || all)
        if (all || _isOld(feed.id)) download(feed),
  ]);

  bool _isOld(String id) {
    var at = state[id]?.at;
    if (at == null) {
      // Not loaded yet.
      final stored = ref.read(storeProvider).deviceValue(_key(id));
      if (stored == null) return true;
      try {
        at = DateTime.parse((jsonDecode(stored) as Map)['at'] as String);
      } catch (_) {
        return true;
      }
    }
    return ref.read(clockProvider).now().difference(at).abs() >= _every;
  }

  Future<void> download(CalFeed feed) async {
    final id = feed.id;
    if (state[id]?.isLoading ?? false) return;
    _set(id, (state) => state.copyWith(isLoading: true));
    String? problem;
    List<CalEvent>? events;
    final now = ref.read(clockProvider).now();
    try {
      final url = feedUrl(feed.url);
      if (url == null) throw const WebException('This is not a web address.');
      final answer = await ref
          .read(webProvider)
          .send('GET', url, headers: {'accept': 'text/calendar, */*;q=0.5'});
      if (!answer.isOk) {
        throw WebException(switch (answer.status) {
          401 || 403 => 'This calendar is private. Use its secret link.',
          404 || 410 => 'There is no calendar at this link any more.',
          final status => 'The server answered with an error ($status).',
        });
      }
      final text = utf8.decode(answer.bytes, allowMalformed: true);
      if (!ref.mounted) return;
      events = await _read(id, text);
      if (events == null) {
        throw const WebException('There is no calendar file at this link.');
      }
      // Gone meanwhile.
      if (!ref.mounted || ref.read(calFeedRepoProvider).get(id) == null) return;
      ref
          .read(storeProvider)
          .setDeviceValue(
            _key(id),
            jsonEncode({'at': now.toUtc().toIso8601String(), 'text': text}),
          );
    } on WebException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'This calendar could not be read.';
    }
    _set(
      id,
      (state) => state.copyWith(
        isLoading: false,
        events: events,
        at: events == null ? null : now,
        problem: () => problem,
      ),
    );
  }

  /// Forgets what was downloaded of a subscription that is gone.
  void forget(String id) {
    ref.read(storeProvider).setDeviceValue(_key(id), null);
    state = {...state}..remove(id);
  }
}

List<CalEvent>? _parse((String, String, DateTime) work) {
  final (id, text, now) = work;
  final events = readIcs(
    text,
    from: now.subtract(repeatReach),
    to: now.add(repeatReach),
  );
  if (events == null) return null;
  final seen = <String>{};
  return [
    for (final event in events)
      if (event.end.isAfter(now.subtract(repeatReach)))
        // The same after each download, so that what is open stays open.
        if ('$_prefix$id:${event.uid}:'
                '${event.start.millisecondsSinceEpoch}'
            case final key when seen.add(key))
          CalEvent(
            id: key,
            title: event.title,
            notes: event.notes,
            start: event.start,
            end: event.end,
          ),
  ];
}
