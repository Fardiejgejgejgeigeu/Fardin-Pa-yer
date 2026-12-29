# FARDIN PLAYER

A Flutter source project for the FARDIN PLAYER cross-platform media player (Android, iOS, Windows). The UI uses a premium dark-and-gold visual direction.

## Included in this source

- Cinematic ~5-second intro (animated storm: dark clouds, rain, lightning, generated rain/thunder sound) with the gold FARDIN PLAYER wordmark; skipped when a file is opened with the app.
- Welcome screen and local account sign-in / registration stored on the device.
- Liquid Glass black-and-gold interface: floating glass navigation bar, glass panels and the FARDIN PLAYER wordmark logo.
- Home screen with search across the local library and music, separate Movies / Series / Music sections, continue watching, favourites, poster tiles with file info, and quick access tiles.
- Download section (opened from the Online Access tab): locked with activation guidance until access is active for the signed-in user; once active, download a file from a direct link with a real HTTP download, progress display, pause/resume (HTTP range requests) and saving to the app's downloads folder.
- Backup and restore (Settings → «پشتیبانگیری و بازیابی»): save the local video library, favourites, continue watching, music playlist, watch stats and settings into one JSON file (chosen with the system save dialog) and restore it on another device after a confirmation; a clear success or error message is shown after each backup or restore. Payment requests and access expiry are not part of the backup file.
- Watch history and stats (bar-chart button on the home screen): a dark glass dashboard with three gold-bordered summary cards (movies watched, series, watch hours), a gold weekly bar chart of watch time per day for the last seven days, and a list of recently watched titles each with a progress bar. Watch time is accumulated while a local video plays and kept per day on the device.
- Payment history and receipts (Online Access tab → «تاریخچهٔ پرداخت و رسیدها»): a gold-bordered summary card shows the current access status and expiry date; below it every payment announcement of the user appears with receipt icon, «۲۰۰ افغانی» amount, date and a coloured status chip (در انتظار / تأیید شده / رد شده). Tapping a row opens a paper-style receipt card with the gold FARDIN PLAYER wordmark, amount, dates and the status stamp.
- App lock (Settings → «قفل برنامه»): set a 4-digit PIN and optionally enable fingerprint / Face ID unlock on supported devices. The lock screen (black gradient, gold FARDIN PLAYER wordmark, four PIN circles, 3×4 round Liquid Glass keypad, fingerprint key in the corner and «رمز را فراموش کردی؟») appears after the intro and whenever the app is reopened; a wrong PIN shakes the dots and stays locked, and biometric unlock removes the lock. Android uses `AudioServiceFragmentActivity` (required by `local_auth`) and iOS declares `NSFaceIDUsageDescription`.
- Backend sync (Supabase, optional): enter the project URL and anon key in Settings and run `supabase/schema.sql` once in the Supabase SQL editor. Then accounts use secure server sign-in (email + password), payment requests and access expiry live on the server, the admin approves payments through server-side functions (RLS-protected tables), and the same account and one-month access work on all devices. The device keeps a local copy of users, requests and expiry as an offline cache. Without backend settings the app keeps working locally as before.
- Watchmode integration (API key entered in Settings): every TMDB detail page has a «کجا تماشا کنم؟» section that lists the legal streaming services carrying the title (region US) with a button to open the service link. Watchmode only finds legal sources; it does not supply the film file itself.
- Admin panel (opened from Settings): view payment requests and approve or reject them, activate both online sections (streaming and download) for one month, see each user's access expiry, and manage users (grant a month, revoke access, delete a user). Everything is stored locally on the device for now; cross-device sync and secure verification need a backend later.
- Global search via TMDB (The Movie Database): search movies and series by exact name and view name, poster, year, genres, overview, cast, director/creator and rating. The API key is entered in Settings (gear icon on the home screen) and stored on the device; a clear message is shown when no key is set. TMDB is the metadata source, not a provider of film files.
- Local video library with a player that has play/pause, seek bar, ±10s skip, volume/mute, fullscreen, favourite toggle and resume from the last watched position.
- Video track controls: choose the audio track embedded in the file, show subtitles embedded in the file or load a separate subtitle file (srt / vtt / ass), and adjust picture brightness and volume. Nothing is generated when a file has no subtitles.
- Music section: pick several audio files into a playlist, album cover and artist/title read from MP3 (ID3v2), FLAC and M4A tags with filename fallback, seek bar, play/pause, previous/next, repeat modes (off / all / one), shuffle, playlist that persists between launches, equalizer with presets, and background playback with notification/lock-screen controls via `just_audio_background`.
- Online-access payment page (Online Access tab): shows the «درخواست فعال سازی دسترسی» instructions, the 200 AFN price for both sections for one month and the official number +93798387418; the user announces payment, the page shows «در حال تایید پرداخت دسترسی» and access stays locked until the admin approves it in the admin panel, which then activates both sections for one month until they expire.
- GitHub Actions workflows for Android APK, Windows build + Inno Setup installer, and unsigned iOS IPA.
- Windows Inno Setup script for creating a Setup installer after a Windows build.

## Important current limitations

This is a source-code foundation, not a verified production release. Flutter SDK was not available in the authoring environment, so `flutter analyze` and platform builds have not been run here.

- Sign-in is local demo-only (accounts and passwords are kept on the device) unless the Supabase backend is configured; then sign-in uses secure Supabase Auth and passwords never touch the device.
- Online global movie metadata search is not connected yet; it needs a commercial metadata API key and appropriate commercial terms.
- No streaming or download catalogue is bundled. A metadata service does not grant streaming or download rights; licensed providers or content owned/authorized by you are required.
- The payment page only records the user's payment announcement and waits for admin approval (local admin panel, or server-side functions when the Supabase backend is configured); there is no online payment gateway, and without backend settings approval happens on the same device.
- Subtitles are only taken from tracks embedded in the file or a separate srt / vtt / ass file; nothing is generated (no AI dubbing or automatic subtitle generation). Brightness is a picture-dimming control inside the player, not a device screen-brightness change.
- The music equalizer is applied with Android's `AndroidEqualizer` (Android only, from `just_audio`); on other platforms the band and preset settings are stored but not applied to the audio output.
- Background playback uses `android/app/src/main/AndroidManifest.xml` (audio service activity, service, receiver and permissions) and `ios/Runner/Info.plist` (`UIBackgroundModes` audio); both files are committed and must be kept when regenerating platform folders.
- The app has not been tested on physical devices. File-picker and media codec support vary by OS and format.
- Opening a file as a command-line argument skips the intro. Forwarding a second file-open request to an already-running desktop instance needs a dedicated desktop single-instance/deep-link implementation.

## Build locally

Install Flutter stable and platform toolchains, then:

```bash
flutter create . --platforms=android,ios,windows --org com.fardin.player
flutter pub get
flutter analyze
flutter run -d windows
```

For Android:

```bash
flutter build apk --release
```

For Windows:

```bash
flutter build windows --release
```

For iOS unsigned build (run on macOS with Xcode):

```bash
flutter build ios --release --no-codesign
```

## GitHub Actions

Workflows are in `.github/workflows/`. Each one builds real artifacts from this source and does not publish the app to stores:

| Workflow | Artifact | Contents |
| --- | --- | --- |
| `windows.yml` | `fardin-player-windows` | `build/windows/x64/runner/Release/**` and `FARDIN_PLAYER_Setup.exe` |
| `android.yml` | `fardin-player-android-apk` | `app-release.apk` |
| `ios.yml` | `fardin-player-ios-unsigned` | `fardin-player-ios-unsigned.ipa` (unsigned, install with a sideloading tool) |

`tools/android_compile_sdk.gradle` is copied to `~/.gradle/init.gradle` by the Android workflow because some Flutter plugin modules declare an older Android compile SDK than the resolved plugin dependencies require.

## API and secrets

Do not commit API keys, signing certificates, private keys, or service-role credentials. Add only public/client-safe API keys through GitHub Actions secrets or runtime configuration after reviewing provider terms. Never put Supabase service-role keys in a Flutter app.
