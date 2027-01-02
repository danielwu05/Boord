# borrd

An offline-first planner and study app for Android, Windows and Linux: tasks, calendar,
flashcards with spaced reviews, study log, diary, habits and gym in one place.

There is no account and no server of ours. borrd works without the internet and
uses it only for what you set up, such as a calendar you subscribe to, and to ask
GitHub once a day for a newer version, which you can turn off in Settings.

## Installing

Download the newest files from the project's releases.

- **Android 7 or newer:** open `borrd-<version>.apk` on the phone and allow the
  install.
- **Linux (x64):** unpack `borrd-<version>-linux-x64.tar.gz` and run
  `./install.sh`. `./install.sh --remove` takes it away again and keeps your
  data. It needs GTK 3, `libsecret`, `xdg-desktop-portal` and glibc 2.38 or
  newer, as in Ubuntu 24.04 and Fedora 39.
- **Windows 10 or newer (x64):** open `borrd-<version>-windows-x64-setup.exe`. It
  needs no administrator. Windows may warn that it does not know the maker,
  because borrd is not signed for Windows. Removing borrd in Windows' settings
  keeps your data.

After that, borrd tells you about new versions and installs them from Settings,
Updates. Your data stays.

Devices sync through a WebDAV server of yours, the local network, or both, set
up in Settings. It is encrypted with your passphrase, which never leaves your
devices.

## Building

borrd is a Flutter app. Some platforms need more than the Flutter SDK:

- **Linux:** the `libsecret` development files, 0.18.4 or newer
  (`libsecret-1-dev` on Debian and Ubuntu, `libsecret-devel` on Fedora,
  `libsecret` on Arch). To run, the app needs `libsecret`, a keyring service such
  as GNOME Keyring for the app lock, and `xdg-desktop-portal` for file dialogs.
- **Windows:** Visual Studio with the C++ desktop workload and its C++ ATL
  component.

With those in place:

```
flutter pub get
flutter run                      # on the connected device or this computer
flutter build apk --release      # Android
flutter build linux --release    # Linux, in build/linux/x64/release/bundle
```

## Releasing

Android only updates an app when the new version has the same key. Make the key
once, keep a copy of it and its password outside this computer, and never put it
in git. Without it, nobody can ever update an installed borrd.

```
keytool -genkeypair -v -keystore ~/borrd-release.jks -alias borrd \
  -keyalg RSA -keysize 4096 -validity 10000
```

Then write `android/key.properties`, which git ignores:

```
storeFile=/home/you/borrd-release.jks
storePassword=...
keyAlias=borrd
keyPassword=...
```

For each release: raise `version` in `pubspec.yaml` (the number after `+` must
grow each time) and `appVersion` in `lib/core/version.dart`, describe it in `CHANGELOG.md`, commit, and run
`tool/release.sh`. It runs all checks and puts the files for Android and Linux in
`dist/`.

Flutter only builds Windows apps on Windows, so GitHub does that after each push
to `main`: see `.github/workflows/windows.yml`. Take the file for the release
from the artifacts of that run, under Actions.

Or let GitHub do all of it: once the version is on `main`, open Actions, Release,
Run workflow. `.github/workflows/release.yml` says which secrets the Android file
needs; without them it is left out, and added by a later run.

By hand, publish the files as a GitHub release with the tag `v<version>`. Keep their
names: installed apps look for the latest release and download the file with the
name for their system. The text of the release is what they show as "What's new".
Add all files before publishing it.

Without `key.properties`, `flutter build apk` signs with this computer's debug
key. An app from such a build has to be removed, and its data with it, before a
release can be installed: make a backup first.

## Testing

```
flutter test                                                  # everything
SHOTS=1 flutter test test/features                            # also draws pages to build/shots
flutter test integration_test/core_flow_test.dart -d <device> # the app on a device
```

The last one installs a debug build on the device, and may remove borrd and its
data from there afterwards. Use an emulator.

## What has been tried

- **Android:** on emulators with Android 15 and Android 8. Not yet on a phone,
  nor with a fingerprint.
- **Linux:** the release build starts and creates its database. Its window,
  keyboard use and the keyring have not been tried by hand.
- **Windows:** GitHub runs all tests on Windows, then installs borrd, starts it
  and removes it. Windows Hello and everyday use have not been tried by hand.
- **macOS and iOS:** planned for later. The projects are set up, but have never
  been built.

## Known limits

- **Mail:** only the inbox, and nothing can be sent yet. New mail is noticed
  while borrd is open. Accounts of Outlook.com and many of Microsoft 365 need
  Microsoft's own sign-in, which borrd does not have yet; Gmail, iCloud and
  Yahoo need an app password. Emails on the device are not encrypted and not
  part of a backup. Dates are only found in emails in English or as numbers.
- **Books:** their files are not synced, and are not part of a backup or an
  export. Books with copy protection and PDFs with a password cannot be opened.
  A highlight in an EPUB stays within one paragraph.
- The app lock keeps people out of the app. It does not encrypt the data.
- A forgotten PIN cannot be recovered. Where the device has a fingerprint or
  face unlock, that can replace it.
- If the stored PIN is damaged on Windows or macOS and there is no fingerprint
  or face unlock, the lock cannot be opened.
