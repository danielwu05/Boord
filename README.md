# borrd

An offline-first planner and study app.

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

An APK built this way is signed with the debug key of the computer that built
it, so another computer cannot update it in place. Make a backup in Settings
before moving to an APK from elsewhere.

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
- **Windows, macOS and iOS:** the projects are set up, but have never been built.

## Known limits

- The app lock keeps people out of the app. It does not encrypt the data.
- A forgotten PIN cannot be recovered. Where the device has a fingerprint or
  face unlock, that can replace it.
- If the stored PIN is damaged on Windows or macOS and there is no fingerprint
  or face unlock, the lock cannot be opened.
