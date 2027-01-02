import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/version.dart';
import '../../data/providers.dart';
import '../../platform/updater.dart';
import '../../platform/web.dart';

/// Where the releases are, for people.
const releasesPage = 'https://github.com/danielwu05/borrd/releases';

/// A version that is newer than this app.
@immutable
class Release {
  const Release({required this.version, this.notes = '', this.file});

  /// Such as `1.1.0`.
  final String version;

  /// What is new, as Markdown.
  final String notes;

  /// Null when this copy of the app cannot update itself.
  final ReleaseFile? file;

  Map<String, Object?> toJson() => {
    'version': version,
    'notes': notes,
    'file': file?.toJson(),
  };

  /// Null unless it is a newer version.
  static Release? fromJson(Object? json) {
    if (json is! Map) return null;
    final version = json['version'], notes = json['notes'];
    if (version is! String || !isNewer(version)) return null;
    return Release(
      version: version,
      notes: notes is String ? notes : '',
      file: ReleaseFile.fromJson(json['file']),
    );
  }

  /// Reads GitHub's answer about its latest release. Null when that is no newer
  /// version, or has no file for [updater] yet.
  static Release? fromGitHub(Object? json, Updater updater) {
    if (json is! Map) throw const FormatException();
    final tag = json['tag_name'] as String;
    if (json['draft'] == true || json['prerelease'] == true) return null;
    if (!isNewer(tag)) return null;
    final version = tag.replaceFirst('v', '');
    final name = updater.fileFor(version);
    ReleaseFile? file;
    if (name != null) {
      for (final asset in json['assets'] as List) {
        if ((asset as Map)['name'] != name) continue;
        file = ReleaseFile.fromJson({
          'name': name,
          'url': asset['browser_download_url'],
          'size': asset['size'],
          'sha256': '${asset['digest']}'.replaceFirst('sha256:', ''),
        });
      }
      // It is still being put together.
      if (file == null) return null;
    }
    return Release(
      version: version,
      notes: json['body'] as String? ?? '',
      file: file,
    );
  }
}

@immutable
class ReleaseFile {
  const ReleaseFile({
    required this.name,
    required this.url,
    required this.size,
    required this.sha256,
  });

  final String name, sha256;
  final Uri url;
  final int size;

  Map<String, Object?> toJson() => {
    'name': name,
    'url': '$url',
    'size': size,
    'sha256': sha256,
  };

  /// Null for anything that is not a file of borrd's releases.
  static ReleaseFile? fromJson(Object? json) {
    if (json
        case {
          'name': final String name,
          'url': final String url,
          'size': final int size,
          'sha256': final String sha256,
        }
        when url.startsWith('$releasesPage/download/') &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
      return ReleaseFile(
        name: name,
        url: Uri.parse(url),
        size: size,
        sha256: sha256,
      );
    }
    return null;
  }
}

/// What this device knows about updates. None of it is synced.
@immutable
class UpdateState {
  const UpdateState({
    this.auto = true,
    this.checkedAt,
    this.release,
    this.foundAt,
    this.isChecking = false,
    this.progress,
    this.isInstalling = false,
    this.problem,
  });

  /// Looks once a day without being asked.
  final bool auto;

  /// When GitHub last answered.
  final DateTime? checkedAt;

  /// A newer version, and when it was first seen.
  final Release? release;
  final DateTime? foundAt;

  final bool isChecking, isInstalling;

  /// Of the download, from 0 to 1. Null when there is none.
  final double? progress;
  final String? problem;

  bool get isBusy => isChecking || isInstalling || progress != null;

  UpdateState copyWith({
    bool? auto,
    DateTime? checkedAt,
    Release? Function()? release,
    DateTime? foundAt,
    bool? isChecking,
    double? Function()? progress,
    bool? isInstalling,
    String? Function()? problem,
  }) => UpdateState(
    auto: auto ?? this.auto,
    checkedAt: checkedAt ?? this.checkedAt,
    release: release == null ? this.release : release(),
    foundAt: foundAt ?? this.foundAt,
    isChecking: isChecking ?? this.isChecking,
    progress: progress == null ? this.progress : progress(),
    isInstalling: isInstalling ?? this.isInstalling,
    problem: problem == null ? this.problem : problem(),
  );
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(
  UpdateController.new,
);

/// Looks for newer versions of borrd on GitHub and installs them.
class UpdateController extends Notifier<UpdateState> {
  static const _key = 'update';
  static const _every = Duration(hours: 24);

  /// After a try without an answer, such as offline.
  static const _again = Duration(hours: 1);

  static final _latest = Uri.parse(
    'https://api.github.com/repos/danielwu05/borrd/releases/latest',
  );

  DateTime? _triedAt;
  File? _ready;
  bool _stopped = false;

  @override
  UpdateState build() {
    try {
      final json =
          jsonDecode(ref.watch(storeProvider).deviceValue(_key) ?? '{}') as Map;
      DateTime? time(String key) =>
          DateTime.tryParse(json[key] as String? ?? '')?.toLocal();
      return UpdateState(
        auto: json['auto'] != false,
        checkedAt: time('at'),
        // Gone once this is that version.
        release: Release.fromJson(json['release']),
        foundAt: time('found'),
      );
    } catch (_) {
      return const UpdateState();
    }
  }

  void _keep() {
    String? time(DateTime? time) => time?.toUtc().toIso8601String();
    try {
      ref
          .read(storeProvider)
          .setDeviceValue(
            _key,
            jsonEncode({
              'auto': state.auto,
              'at': time(state.checkedAt),
              'release': state.release?.toJson(),
              'found': time(state.foundAt),
            }),
          );
    } catch (_) {
      // It is looked up again after a restart.
    }
  }

  void setAuto(bool on) {
    state = state.copyWith(auto: on);
    _keep();
    if (on) wake();
  }

  /// For `FeatureModule.wake`.
  void wake() {
    if (!state.auto) return;
    final now = ref.read(clockProvider).now();
    bool recent(DateTime? time, Duration wait) =>
        time != null && now.difference(time).abs() < wait;
    if (recent(state.checkedAt, _every) || recent(_triedAt, _again)) return;
    unawaited(check(quiet: true));
  }

  /// Asks GitHub. Never throws; [quiet] keeps quiet about problems too.
  Future<void> check({bool quiet = false}) async {
    if (state.isBusy) return;
    final now = _triedAt = ref.read(clockProvider).now();
    state = state.copyWith(isChecking: true, problem: () => null);
    String? problem;
    try {
      final answer = await ref
          .read(webProvider)
          .send(
            'GET',
            _latest,
            headers: {'accept': 'application/vnd.github+json'},
            most: 4 << 20,
          );
      if (!ref.mounted) return;
      if (!answer.isOk) {
        throw WebException('GitHub answered with an error (${answer.status}).');
      }
      final release = Release.fromGitHub(
        jsonDecode(utf8.decode(answer.bytes)),
        ref.read(updaterProvider),
      );
      final isNew = release?.version != state.release?.version;
      if (isNew) _ready = null;
      state = state.copyWith(
        checkedAt: now,
        release: () => release,
        foundAt: isNew ? now : null,
      );
      _keep();
    } on WebException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'The answer of GitHub could not be read.';
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      isChecking: false,
      problem: () => quiet ? null : problem,
    );
  }

  /// Downloads the update, makes sure that it arrived whole, and installs it.
  /// Never throws.
  Future<void> install() async {
    final file = state.release?.file;
    if (state.isBusy || file == null) return;
    final updater = ref.read(updaterProvider);
    _stopped = false;
    String? problem;
    try {
      var ready = _ready;
      if (ready == null || !ready.existsSync()) {
        state = state.copyWith(progress: () => 0, problem: () => null);
        ready = File('${(await updater.folder()).path}/${file.name}');
        await ref
            .read(webProvider)
            .download(
              file.url,
              ready,
              most: file.size,
              onBytes: (bytes) {
                if (!ref.mounted || _stopped) return false;
                final progress = file.size == 0 ? 1.0 : bytes / file.size;
                // Each percent is enough to draw.
                if (progress - (state.progress ?? 0) >= 0.01) {
                  state = state.copyWith(progress: () => progress);
                }
                return true;
              },
            );
      }
      if (!ref.mounted) return;
      state = state.copyWith(
        progress: () => null,
        isInstalling: true,
        problem: () => null,
      );
      // Each time, as the file may have waited a while.
      if ('${await sha256.bind(ready.openRead()).first}' != file.sha256) {
        _ready = null;
        ready.deleteSync();
        throw const UpdateException(
          'The download was damaged, so nothing was installed. Try again.',
        );
      }
      _ready = ready;
      await updater.install(ready);
    } on WebException catch (error) {
      problem = _stopped ? null : error.message;
    } on UpdateException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'The update could not be installed.';
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      progress: () => null,
      isInstalling: false,
      problem: () => problem,
    );
  }

  /// Ends the download.
  void stop() => _stopped = true;
}
