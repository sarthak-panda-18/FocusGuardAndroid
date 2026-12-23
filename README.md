# FocusGuard for Android

**Stay locked in. Protect your focus.**

FocusGuard is a calm, privacy-first Android app that tracks your screen time accurately, blocks distracting apps and harmful websites automatically, and helps you build daily focus habits — **100% locally on your phone** with zero ads, zero accounts in the cloud, and zero tracking.

> **Current Android Release:** `v1.1.1.0` (`com.sarthakpanda.focusguard`)
> **Minimum Android:** Android 8.0 (API 26) or newer

---

## Features

- **Accurate Screen Time Dashboard**
  - Matches Android Digital Wellbeing timing closely (excludes system UI & home launcher).
  - Clean daily-limit progress ring with live ticking seconds, remaining time (`Xh Ym left today`), and editable daily limit (`30m` – `12h`).
  - 7-day trend chart, peak hours breakdown, custom date picker, phone unlock counter, and Top Apps list with open counts and one-tap **Block**.

- **Focus Mode**
  - Start, **Pause / Resume**, and **Stop** focus sessions with custom durations (`25m`, `45m`, `60m`, `90m`, or slider).
  - Optional **Strict Mode** (locks stopping until the timer finishes), **Pomodoro cycles**, and a draggable floating mini-timer bubble.
  - One-tap blocking for **Social media**, **Safe & 18+**, **Gambling**, **Distracting apps**, and custom domains/keywords.
  - **Study-Only YouTube:** Pick multiple fields of study and subjects together to allow lectures while filtering out Shorts and entertainment.

- **Recurring App Block Schedules**
  - Create multiple daily schedules (e.g., **College: 8:30 AM – 5:00 PM, Mon–Fri**), including overnight windows.
  - Automatically blocks selected apps 24/7 even when Focus Mode is off, showing a live **`Active now`** badge.
  - When a blocked app is opened, FocusGuard displays: *"You cannot open this App right now — Make sure that you're focused Lad !!"* with a **Go to Home** button.

- **Scheduled Event Reminders**
  - Add tasks with a pre-alert (default **5 minutes before**) and exact-time notification — works even while the app is minimized.

- **First-Install Experience & Polish**
  - Cursive handwriting **FocusGuard** preloader with a minimal geometric logo.
  - Animated onboarding flashcards explaining FocusGuard's core features.
  - Offline **Create account** screen (*Atelier Pendant* design) that syncs your name to your Dashboard greeting.
  - **Warm Cream & Espresso** light/dark themes with smooth 60/90/120/144Hz swipeable navigation.

---

## Permissions Explained (Android Shield)

FocusGuard asks for these once during setup, and you can manage all 6 anytime in **Settings → Android Shield Permissions**:

| Permission | Why It's Needed |
| --- | --- |
| **Usage Access** | Measures daily screen time, hourly charts, and Top Apps usage. |
| **Site Blocker VPN** | Filters blocked domains (Social, 18+, Gambling, custom) **locally on-device** using DNS. No traffic is sent to any remote server. |
| **Accessibility Guard** | Detects blocked apps, active schedules, browser tabs, and YouTube Shorts. |
| **Display Over Apps** | Shows the optional floating countdown bubble and Focus Shield overlay. |
| **Notifications** | Delivers focus timer updates, session completions, and scheduled event reminders. |
| **Battery Unrestricted** | Prevents Android OEM battery savers from stopping Focus Mode or schedules in the background. |

---

## Install (Free APK)

1. Download **`FocusGuard_v1.1.1.0.apk`** from the repository's **Releases** page (or directly from the project folder).
2. Open the APK on your Android phone and allow **Install from unknown sources** if prompted.
3. Complete the short onboarding flashcards and local signup.
4. Grant the required **Android Shield Permissions** in **Settings** to enable tracking and blocking.

---

## Build From Source

**Requirements:** Flutter SDK (`3.x+`), Android SDK, Java 17+.

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The release APK is generated at:
`build/app/outputs/flutter-apk/app-release.apk`

---

## Privacy

- All screen-time stats, phone unlocks, reminders, schedules, and account details are stored **strictly on your device** in local SQLite (`focusguard.db`) and `SharedPreferences`.
- No cloud backend, no analytics SDKs, no ads, and no data selling.
- You can export your data as CSV or clear all local history anytime in **Settings**.

---

## FocusGuard Ecosystem

- **FocusGuard for Windows:** Available on the [Microsoft Store](https://apps.microsoft.com/detail/9NT95FD2SQLJ)
- **FocusGuard for Android:** This repository (`v1.1.1.0`)

---

## Author

Built by **Sarthak Panda** ([sarthak-panda-18](https://github.com/sarthak-panda-18)).
