#!/bin/bash
# Checks everything and builds the files of a release into dist/.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
[ -f android/key.properties ] || {
  echo 'There is no android/key.properties. See "Releasing" in the README.' >&2
  exit 1
}
[ -z "$(git status --porcelain)" ] || {
  echo 'Some changes are not committed.' >&2
  exit 1
}

flutter analyze
flutter test
flutter build apk --release
flutter build linux --release

rm -rf dist
name="borrd-$version-linux-x64"
mkdir -p "dist/$name"
cp build/app/outputs/flutter-apk/app-release.apk "dist/borrd-$version.apk"
cp -r build/linux/x64/release/bundle "dist/$name/app"
cp linux/package/install.sh linux/package/borrd.png "dist/$name/"
tar -C dist -czf "dist/$name.tar.gz" "$name"
rm -r "dist/$name"
(cd dist && sha256sum borrd-* > SHA256SUMS)
echo "Ready in dist/:"
ls dist
