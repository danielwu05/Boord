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
