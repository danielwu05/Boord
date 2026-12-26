# borrd: design

Status: approved by the user on 2026-12-26.

Items marked **(call)** were chosen by Claude and are open to correction. Everything
else comes from the user, the architecture whiteboard or the wireframe.

## Sources

- Backbone: "Multiplatform Planner + Study App Architecture" whiteboard
  (https://claude.ai/artifact/QsjWyKBhKprvUUAVboaNqG)
- Frontend: "borrd wireframe"
  (https://claude.ai/artifact/PRJnXgnap1R6BGBKJagBzh)

Where they disagree, the whiteboard decides architecture and the wireframe decides
screens and behaviour. What the user says later beats both.

## Intent

One app that joins a planner, calendar, diary, habit tracker, flashcards, study log
and more. Every review and study session feeds a model that predicts what is about to
be forgotten and puts the review on the calendar.

Assumed purpose **(call)**: the user's own daily study app, so data safety comes first.

## Goals

- Work fully offline, with no servers.
- Look and behave the same on Linux, Android, Windows, macOS and iOS.
- Schedule reviews with real FSRS, for topics as well as flashcards.
- Keep every change as a commit that can be inspected and restored.
- Match the wireframe's screens, movable widgets, styles and responsive layouts.

## Non-goals

- Browser extension, OneDrive, or any borrd server.
- For now: a smartwatch app. It is a separate project.

## Anti-goals

- Losing or silently overwriting user data.
- Showing the wireframe's sample data or made-up numbers as if they were real.
- A feature that quietly works on one platform and is missing on another.

## Platforms

Linux and Android are built and run first, since this machine can do both. Windows
follows when a Windows machine or build service is available. macOS and iOS are
released later, but they constrain the code from the first day.

### Rules that keep platforms consistent

1. **One interface.** borrd draws its own components from its own style tokens. There
   are no separate Material-looking and Apple-looking versions.
2. **Layout follows window width, never the operating system.** Breakpoints come from
   the wireframe: up to 640, up to 1000, wider, and 1700 and up.
3. **Fonts are bundled** in the app, so text measures the same everywhere and offline.
4. **Platform code sits behind interfaces.** Notifications, secure storage, biometrics,
   file picking, network discovery, speech, tray and home-screen widgets each have one
   Dart interface. Screens never check which platform they are on.
5. **Dependency rule.** A package is added only after checking that it supports all five
   platforms, or that it sits behind an interface with a named plan for the others.
6. **All five platform folders exist from the first commit**, with the same app
   identifier, name and icon.
7. **One database engine version** ships with the app; the system SQLite is not used.
8. **Shortcuts are defined once** and map to Ctrl or Cmd.
9. **Touch and pointer both work everywhere**: no hover-only or right-click-only action.

### Apple limits to design for now

| Limit | What we do from the start |
|---|---|
| iOS gives little background time | Sync on open, during use and on leaving, on every phone |
| iOS caps pending local notifications (64) | Schedule a rolling window and refill it when the app opens |
| Local network use needs permission and declared services | Discovery uses Bonjour/mDNS services, not raw broadcast |
| Sandboxed file access | Import copies files into the app's storage; no saved outside paths |
| Home-screen widgets need native code | Widgets read one small shared snapshot, not the database |
| Building needs a Mac | A hosted macOS build can check compilation later, if the user wants the code on GitHub |

Until those checks run, macOS and iOS support is designed for but **unverified**, and
is described that way.

## Approaches considered

1. **Flutter, native screens (picked on the whiteboard).** One interface on all five
   platforms. The wireframe has to be rebuilt as real screens.
2. **Wrap the wireframe's HTML in Tauri.** Quicker first screen, but each platform uses
   a different browser engine, which works against consistency, and the wireframe's
   data layer is all fake.
3. **Kotlin Multiplatform.** Viable, but gains nothing here over Flutter.

## Architecture

    screens  ->  feature logic  ->  repositories  ->  commit log + SQLite
                      |                                     |
                 review engine                         sync transports
                                                    (LAN, WebDAV, drives)

### Data and commits

- Every record has a globally unique id, a type and fields.
- A change is a commit: id (content hash), parent commits, device id, hybrid logical
  clock time, and a list of field operations.
- Writing the commit and updating the readable tables happen in one transaction.
- Tables can be rebuilt from commits at any time. A test proves it.
- Deleting writes a tombstone. Restoring writes a new commit, so history is never
  rewritten.
- Review results are append-only and never conflict.

### Merging

- Different fields: both changes apply.
- Same field: the later clock wins, and the other value stays in history.
- Diary and note text changed on two devices **(call)**: both versions are kept and the
  user picks or joins them.
- Devices that receive the same commits in any order end in the same state.

### Review engine

- FSRS for cards and topics, running on the device.
- Default parameters at first; retrains on the user's history once there is enough.
- Topics are graded by blurt recall, quiz, re-reading notes or self-rating.
- Confidence is stored with a review, for the calibration chart.
- Topic mastery is the average predicted recall across its cards and reviews.
- Placement uses review windows first, then free time, and keeps classes and personal
  blocks free. It respects target recall, daily limit and new cards a day.

### Sync (stage 2)

- Devices swap missing commits over the local network or as files in the user's drive.
- Drives: WebDAV first, since it needs no developer key; then Google Drive and Dropbox
  once the user has registered keys.
- **(call)** All synced data is always encrypted with a passphrase that stays on the
  devices. The wireframe's separate "encrypt the diary" switch is therefore dropped.
- Devices pair with a code before they exchange anything on the local network.
- App lock PIN and biometrics stay on each device and never sync.

## Stages

Each stage gets its own implementation plan and ends in an app that can be used.

**Stage 1: core**
- Shell: sidebar, phone tab bar with edit, More sheet, search, quick capture and inbox,
  editable layouts, all wireframe styles, app lock, settings.
- Screens: Today, Calendar, Schedule, Planner, Diary, Habits, Flashcards, Review
  session, Study log, Topics, Gym, Weeks of life, History.
- Commit log, history, restore, FSRS and review placement.
- Export of everything as Markdown, plus a full backup file and restore.

**Stage 2: sync and study tools**
- LAN sync, WebDAV, Google Drive, Dropbox.
- Stats, Topic map, Exam mode, Study plan, notifications.
- Anki, CSV, JSON and Markdown cards; calendar files and subscriptions.
- Focus timer that logs finished rounds; weather for a chosen place.

**Stage 3: reading and media**
- PDF and EPUB reader, highlights, notes, speed reader.
- Dictionaries, translation, vocabulary, word of the day with speech.
- Watch in borrd (below): YouTube links and the user's own video and audio files.
- Speech to text for media without subtitles.
- Text scanning of photos and PDF pages, and the screen scanner (below).
- Home-screen widgets and desktop tray.

Pages from later stages stay out of the menu until they work **(call)**.

## Screen scanner (stage 3)

Requested by the user: reads the words on the whole screen in any app, looks them up in
the downloaded dictionaries and makes each one a button. Tapping a word opens its
translation, meaning and sentence, with "Save word". Saved words become flashcards.

borrd must be complete without any other app. The scanner has two modes that share the
same recognition, lookup and word popup.

### Single scan

Started by hand. borrd takes one still picture, recognises the words and language on the
device, and shows the picture full screen with a button over each word. Closing it
discards the picture.

### Live scan

Switched on by hand; keeps reading the screen and marks words over the running app.

- **(call)** It checks for changes at an interval the user can set, but runs recognition
  only when the picture changed and has settled. Marks hide while the screen moves.
- **(call)** By default it marks only words not yet in the vocabulary, with a thin
  underline, so the app underneath stays readable.
- **(call)** Marks must not steal taps from the app. On desktop, words become clickable
  while a key is held; on Android, a floating borrd button switches word tapping on.
- borrd's own marks must not be read back as screen text.
- A visible indicator shows while it runs. The user can exclude apps. It stops when the
  screen locks, or after a set time. Pictures are never saved or synced.

**Listening option.** Live scan has a switch: Screen text, Audio, or Both. Off by default.

- With audio on, the speech model from the wireframe (small, medium or large) writes
  captions of what the device is playing, in a movable strip with tappable words.
- **(call)** With Both, a spoken line that matches text already on screen is shown once.
- **(call)** Only the last few seconds of sound are held in memory. A clip is kept only
  when the user saves a word from it. Nothing is uploaded.
- Capturing sound: Windows, macOS and Linux can capture system audio. Android 10 and
  later can, unless the playing app refuses, which streaming apps often do.
- Both models together use more battery, so phones start with the small speech model.

### Platform support

Expected from each system's rules. None of it is tested yet.

| Platform | Single scan | Live scan |
|---|---|---|
| Windows | Yes; some full-screen games may not capture | Yes |
| macOS | Yes, with Screen Recording permission | Yes |
| Linux | Yes; some desktops ask permission or need the shortcut set by hand | Depends on the desktop; GNOME on Wayland does not let apps draw over others this way |
| Android | Yes; permission for each capture session | Yes, with the extra "display over other apps" permission |
| iOS | Screenshot shared to borrd, or a Shortcut that does both | Not over other apps. Floating subtitles without tappable words are a later experiment, not a promise |

On iOS the feature is presented as "scan a screenshot", and Live is not shown.
Protected video and banking apps can come out black everywhere.

### Order of work

1. Small capture tests on Linux and Android, before the full feature.
2. Single scan in borrd, plus sharing images or selected text to borrd.
3. Watch in borrd.
4. Live scan with the listening option on Linux and Android, then Windows and macOS.
5. Optional: the same package inside the internal browser of Chronos, the user's other
   app. Real page text is read directly there; images use the scanner. Chronos passes
   saved words to borrd. Nothing in borrd depends on it.

**(call)** One recognition model is used on all platforms, not each system's own.
Japanese needs word splitting, and conjugated words must be traced to their dictionary
form. The photo and PDF scanner uses the same result view.

## Watch in borrd (stage 3)

The user opens a YouTube link or a media file and taps any subtitle word. Existing
subtitles are used first; the speech model writes them when there are none. It is a
player for one chosen video, with no feed, Shorts or recommendations **(call)**.

To check before building: YouTube's terms, how to get subtitles and sound within them,
and whether the player works on Linux and Windows. Files do not depend on YouTube.

### With Chronos

The player must not become a way around the user's Chronos limits.

- **(call)** On phones with Chronos installed, YouTube links open in its internal browser
  by default, where its filters, blocks and time counting already apply. The shared
  package adds tappable subtitles there, and saved words go to borrd.
- **(call)** On computers that browser is not available: Chronos works through its browser
  extension, which cannot see borrd's player. There borrd plays the video itself, asks
  Chronos whether YouTube is allowed, and reports the time watched. This needs a small
  local connection that Chronos would have to offer.
- **(call)** Starting from Chronos: on phones, a button (name undecided, "Decode" proposed) in its internal browser
  turns on tappable subtitles for the video already open, without leaving Chronos. On
  computers, the same button from the existing Chronos extension opens the
  video in borrd at the same moment. Both can also save the video to a borrd topic. The
  buttons show only when borrd is installed.
- Time watched with tappable words on, or in borrd, counts toward the normal YouTube limit
  (decided by the user).
- borrd has a setting to change this. The user's own files always play in borrd.
- Chronos needs changes first: on phones, open a specific video (today it opens a
  service's start page) and include the shared package; on computers, the connection above. Until then, borrd says that Chronos does
  not count or filter YouTube watched in borrd.
- Without Chronos, everything plays in borrd.

## Behaviour that applies everywhere

- A new install starts empty, with the wireframe's empty-state messages.
- Cut-off text opens in full when tapped. Text sizes from 80% to 160% must not break
  any layout.
- Failed imports, syncs and saves say what happened and leave existing data untouched.

## Testing

- Unit tests written first for commits, merging, FSRS, placement and date handling.
- Randomised tests: shuffled commit order must give the same final state.
- FSRS is checked against published reference results.
- Each screen is tested at phone, tablet and desktop widths, at 100% and 160% text.
- Each stage is run for real on Linux and on an Android emulator before it is called
  done.

## Left to the builder

Package choices within the dependency rule, folder structure, table layout, state
management and animation details.
