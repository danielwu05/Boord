/// The version of this app. A test makes sure that it is the one of
/// `pubspec.yaml`, so raise both for a release.
const appVersion = '1.0.0';

/// Whether [version], such as `1.2.0` or `v1.2.0`, is newer than [than]. False
/// for anything that is not a finished version.
bool isNewer(String version, {String than = appVersion}) {
  final a = _parts(version), b = _parts(than);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

List<int>? _parts(String version) {
  final match = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$')
      .firstMatch(version);
  return match == null
      ? null
      : [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
}
