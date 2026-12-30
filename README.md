# ASCII Forge (Flutter)

[![Flutter CI](https://github.com/Mr-NobodyX7777/ascii_forge_app/actions/workflows/flutter.yml/badge.svg)](https://github.com/Mr-NobodyX7777/ascii_forge_app/actions/workflows/flutter.yml)

Turn images, GIFs and videos into ASCII art, **offline, on your phone**. The rendering engine is written in Dart, so nothing is uploaded anywhere.

This repository contains the app's source code only (`lib/`, `assets/`, `test/`, `pubspec.yaml`). It does not include the generated `android/`, `ios/` and `windows/` folders. You create a fresh Flutter project and copy these files into it (see **Set it up** below).

## Download

Don't want to set up Flutter? Install the ready-made Android app from the **[Releases](https://github.com/Mr-NobodyX7777/ascii_forge_app/releases)** page: download `app-arm64-v8a-release.apk` (for almost all modern phones), open it and allow "install from unknown sources" when Android asks. Play Protect may warn that the app is unrecognised, because it is not from the Play Store.

## Features

- **Image Studio**: five styles (classic monochrome, full RGB, green terminal, Matrix, custom characters), character set and density, character size, brightness, contrast, saturation, background colour, colour palettes, resolution 640-2560 px, PNG and TXT export, live before/after slider.
- **GIF Studio and Video Studio** (Android and desktop): convert a video to an ASCII MP4 (audio kept) and/or an animated GIF. Choose frame rate and length, add an optional audio-waveform strip, pick any moment of the video with a slider to preview the look first, and cancel any time. Temporary files are cleaned up automatically.
- **Open from a link**: direct links to a video or image file.
- **Optional download server**: connect the app to your own yt-dlp download server (the one on your computer, over Wi-Fi) to use YouTube and other site links. Includes a "Server files" screen with preview, use, save to phone and delete.
- **In-app player**: full-screen, automatic landscape/portrait, fit or fill (Android, iOS and macOS).
- **Saved projects**: keep your favourite look settings on the device.

## Set it up

You need [Flutter](https://docs.flutter.dev/get-started/install) installed (`flutter doctor` should be happy).

1. **Create a new Flutter project.** The name must be `ascii_forge` (the code imports `package:ascii_forge/...`). Do not put it inside OneDrive or a folder with spaces in the path; `C:\dev` is fine.

   ```bash
   flutter create ascii_forge
   cd ascii_forge
   ```

2. **Copy this repository's files into it**, replacing what is there. Delete the generated `test/widget_test.dart` first.

   | From this repo | Into your project |
   |---|---|
   | `lib/` | `lib/` (replace everything) |
   | `assets/` | `assets/` |
   | `test/` | `test/` |
   | `pubspec.yaml` | `pubspec.yaml` (replace) |
   | `analysis_options.yaml` | `analysis_options.yaml` (replace) |

3. **Android settings** (needed for video):

   - In `android/app/build.gradle.kts`, inside `defaultConfig { ... }`, change `minSdk = flutter.minSdkVersion` to:

     ```kotlin
     minSdk = 24
     ```

     (In an older project with `build.gradle` instead of `.kts`, it is `minSdkVersion 24`.)

   - In `android/app/src/main/AndroidManifest.xml`, add the internet permission above `<application`, and allow plain-HTTP to your own server on the local network by adding `android:usesCleartextTraffic="true"` to the `<application` tag:

     ```xml
     <uses-permission android:name="android.permission.INTERNET"/>
     <application
         android:label="ascii_forge"
         android:usesCleartextTraffic="true"
         ...>
     ```

4. **Run it:**

   ```bash
   flutter pub get
   flutter run
   ```

   Run the engine tests with `flutter test`.

### Windows notes

Turn on Developer Mode (`start ms-settings:developers`) before building, or plugin builds fail with a symlink error.

## Using the download server (optional)

The app talks to a separate download server that you run on your own computer (it uses yt-dlp, so it can read YouTube and many other sites). The app only needs its address and API key:

1. Start the server on your computer and note its address (for example `192.168.1.20:8765`) and the API key from its settings.
2. In the app open **Video Studio** or **GIF Studio**, tap **Server**, enter both, and press **Test**.
3. Tap **From link** and paste a link, or open **Server files** to reuse something already downloaded.

Your phone and computer must be on the same Wi-Fi. The API key is stored in the device's secure storage. Never put your key in code or commit it.

## Platform support

| | Android | Windows / macOS / Linux | Web |
|---|---|---|---|
| Image Studio | yes | yes | yes |
| GIF / Video Studio | yes | yes (not regularly tested) | no (needs ffmpeg) |
| In-app player | yes | macOS only | n/a |

Most development and testing is on Android.

## How it works

Frames are read with a bundled ffmpeg (`ffmpeg_kit_flutter_new`), each frame is turned into text and drawn in the app (the renderer in `lib/engine/render.dart` is plain Dart and unit-tested), then ffmpeg encodes the MP4 and GIF. Big files are streamed through the disk instead of being loaded into memory.

## Known limits

- The first Android build downloads ffmpeg libraries, so it needs internet and takes a while.
- Emulators with 16 KB memory pages can crash on the native ffmpeg libraries. Use a normal emulator image or a real phone.
- Downloading from sites like YouTube may break those sites' terms of service. Use it for your own content and personal use.

## License

GPL-3.0. See [LICENSE](LICENSE). The app bundles the full (GPL) build of ffmpeg through `ffmpeg_kit_flutter_new`, so the app as a whole is released under the GPL and its source stays available here. The bundled IBM Plex Mono font is under the SIL Open Font License (`assets/fonts/license.txt`).
