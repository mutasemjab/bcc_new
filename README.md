# BCC Chat

تطبيق مراسلة فوري (Real-time) مبني بـ **Flutter + Firebase** بمعمارية **Clean Architecture** وإدارة حالة **BLoC**، مع مكالمات صوت وفيديو عبر **Agora**.

A real-time messaging app built with Flutter, Firebase, BLoC and Clean Architecture, with Agora-powered voice & video calls.

---

## ✨ الميزات | Features

| | |
|---|---|
| 🔐 **Auth** | Email/password (sign up, sign in, reset) and phone number + SMS OTP (auto-retrieval on Android) |
| 💬 **Messaging** | Text, photos (multi-select), video, **voice notes with a real recorded waveform**, documents, **location** (OpenStreetMap preview, no API key) |
| ✅ **Receipts** | Pending ⏱ → Sent ✓ → Delivered ✓✓ → Read ✓✓ (blue), per participant, with a "Message info" sheet |
| ✍️ **Live** | Typing indicators, online / last seen, unread counters, offline-first (Firestore cache) |
| 💡 **Interactions** | Swipe-to-reply, quoted replies, emoji reactions, edit (15 min), delete for me / for everyone, copy, emoji keyboard |
| 👥 **Groups** | Create with photo & description, admins, add/remove members, promote/dismiss admins, leave (auto-promotes next admin), system notices |
| 📞 **Calls** | 1:1 and **group** voice & video calls via Agora: ringing screen, draggable PiP self-view, grid for groups, mute / camera / speaker / switch camera, call log with missed calls |
| 🟢 **Stories** | Text stories (colour backgrounds) and photo stories with captions, 24h expiry, segmented rings, tap/hold/swipe viewer, "viewed by" list |
| 🔔 **Push** | FCM notifications for messages and incoming calls (Cloud Functions), tap to open the chat |
| 🎨 **Design** | Custom design system: royal-blue → aqua gradient, glassmorphism bottom bar, painted chat wallpaper, dark & light themes, micro-animations everywhere, Plus Jakarta Sans + IBM Plex Sans Arabic |
| 🛡 **Security** | Firestore & Storage security rules for every collection; Agora tokens minted server-side for call members only |

---

## 🏛 المعمارية | Architecture

```
lib/
├── app/                      # Composition root: DI (get_it), router (go_router), shell
├── core/                     # Theme, shared widgets, errors, utils, platform services
└── features/
    ├── auth/                 # Email + phone auth, session/presence
    ├── users/                # Profiles, search, contact info
    ├── chat/                 # Chats, messages, groups
    ├── calls/                # Agora RTC + Firestore signalling
    ├── status/               # Stories
    └── settings/
        └── <feature>/
            ├── domain/       # Entities, repository interfaces, use cases  (pure Dart)
            ├── data/         # Models, Firebase data sources, repository impls
            └── presentation/ # BLoCs/Cubits, pages, widgets
```

- **Dependency rule:** `presentation → domain ← data`. Domain has no Flutter/Firebase imports.
- Repositories return `Either<Failure, T>` (fpdart); Firebase exceptions never reach the UI.
- One BLoC per screen + session-wide BLoCs (`SessionBloc`, `ChatListBloc`, `StatusBloc`, `IncomingCallCubit`, `CallLogCubit`) started/stopped by auth state.

### Firestore data model

```
users/{uid}                     name, nameLower, about, photoUrl, email, phone, isOnline, lastSeen, fcmTokens[]
chats/{chatId}                  isGroup, participants[], admins[], name, photoUrl, description,
                                lastMessage{}, updatedAt, unread{uid:n}, typing{uid:bool}, pinnedBy[], mutedBy[]
chats/{chatId}/messages/{id}    senderId, type, text, mediaUrl, fileName, fileSize, durationMs, waveform[],
                                latitude, longitude, replyTo{}, createdAt, deliveredTo[], readBy[],
                                reactions{uid:emoji}, deletedFor[], deletedForEveryone, isEdited
statuses/{id}                   userId, type, text, backgroundColor, mediaUrl, createdAt, expiresAt, viewers[]
calls/{callId}                  chatId, callerId, type, isGroup, participants[], joined[], declined[], status, …
```
1:1 chat ids are deterministic: `sorted(uidA, uidB).join('_')`.

---

## 🚀 التشغيل | Setup

**Requirements:** Flutter **3.50+**, Node 22, Firebase CLI, a Firebase project on the **Blaze** plan (needed for Cloud Functions), an Agora account.

### 1) Install dependencies
```bash
flutter pub get
```
The Android and iOS platform folders are included. Preserve their registered
application IDs and signing configuration.

### 2) Firebase
1. Create a project in the Firebase console.
2. **Authentication** → enable **Email/Password** and **Phone**. Configure the SMS region allowlist for the countries served by the app; an empty allowlist blocks even configured test phone numbers.
3. Create **Firestore** and **Storage**.
4. Connect the app:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure      # overwrites lib/firebase_options.dart
   ```
5. Deploy rules, indexes and functions:
   ```bash
   cd functions && npm install && cd ..
   firebase deploy --only firestore:rules,firestore:indexes,storage,functions
   ```

### 3) Android
- In `android/app/build.gradle(.kts)` set `minSdk = 24`.
- Add your debug/release **SHA-1 and SHA-256** in Firebase project settings (required for phone auth).

### 4) iOS
The native project is included in `ios/` and targets **iOS 15+**. Use Flutter
**3.50+**, Xcode and CocoaPods. Dependencies are installed through CocoaPods;
Swift Package Manager is disabled for this project's current plugin versions.

The existing App Store identity is **com.ammar.chat**, Apple app **1668432103**,
team **82PBNY2WBH**. Release **5.1.0 (7)**, set in `pubspec.yaml`, was submitted
for App Review on **November 22, 2026 at 16:38 GMT+2** and is **Waiting for Review**.
It is configured to release automatically after approval.
[App Store Connect submission](https://appstoreconnect.apple.com/apps/1668432103/distribution/reviewsubmissions/details/df20f22a-9879-4d7a-8ca4-b233f2f75094).
Build 6 was uploaded, then superseded after phone-auth testing exposed a
notification initialization issue in the older Firebase plugins. The Firebase
dependencies now include support for Flutter's UIScene lifecycle. Reviewer phone sign-in was verified through the code step and profile creation on an iOS 26.5 simulator. The Firebase SMS allowlist covers Jordan, Egypt, Kuwait, the United Arab Emirates and the United States, matching current App Store availability.
Do not replace the bundle ID with the Android application ID.

The Firebase iOS registration belongs to **bccnew-53344**. On a fresh checkout,
restore the ignored native config with the Firebase CLI:

```bash
firebase apps:sdkconfig IOS 1:165152817211:ios:9f08dfb27cdeac871ddc1e \
  --project bccnew-53344 --out ios/Runner/GoogleService-Info.plist
flutter pub get
flutter build ios --simulator --debug
```

Permissions for camera, microphone, photos, contacts and location, Firebase
phone-auth callbacks, foreground notifications, APNs entitlements, app icons,
a branded native launch screen and the privacy manifest are configured. Background modes cover audio and remote
notifications. Incoming calls use standard APNs alerts; this app does not
implement PushKit/CallKit.

Group invites use Universal Links on `bccnew-53344.web.app` and
`bccnew-53344.firebaseapp.com`. The matching association file is deployed through
Firebase Hosting. Publish future link-page changes with:

```bash
firebase deploy --only hosting --project bccnew-53344
```

For signing, sign in to the **Ammar Zidan** team in Xcode and open
`ios/Runner.xcworkspace`. Apple Development and Apple Distribution certificates
were created on the setup Mac on 22 November 2026 and expire on 22 November 2027.
Other Macs need their own signing setup or a secure transfer of the signing identity.

Firebase → Project settings → Cloud Messaging → **BCC Chat iOS** is configured
with topic-specific APNs keys for `com.ammar.chat`: development **R5M3JGSY48** and
production **M8A853P6CD**, both for team **82PBNY2WBH**. The private `.p8` files are
stored outside the repository in `~/.config/bcc-chat/ios/` on the setup Mac.
Keep a secure backup: Apple permits each key to be downloaded only once.
Private keys and provisioning profiles must stay out of Git.

Create the App Store archive and IPA after signing is available:

```bash
flutter build ipa --release --export-options-plist=ios/ExportOptions.plist
```

On the first signed build, macOS may ask to let `codesign` access the new signing
key. Complete that Keychain prompt locally with the Mac login password.

The export preserves the version and build number from `pubspec.yaml`. Increase
the build number for each subsequent upload. Validate the archive in Xcode
Organizer, then upload it to the existing App Store Connect app. Real-device
testing must cover phone authentication, push delivery/taps, microphone/camera,
voice/video calls, contacts, media sharing and background audio before release.

### 5) Agora (calls)
1. Create a project at console.agora.io → copy the **App ID** and enable the **App Certificate** (secure mode).
2. The current function reads `AGORA_APP_ID` and `AGORA_APP_CERTIFICATE` from its
   environment. Both are already configured on `bccnew-53344`, and the deployed
   App ID matches the app. For a new deployment, configure the ignored
   `functions/.env` as described in `functions/index.js`, then deploy functions.
   Never put the App Certificate in Flutter code or source control.
3. Run the app with the App ID:
   ```bash
   flutter run --dart-define=AGORA_APP_ID=your_app_id
   ```

### 6) Tests
```bash
flutter test
```

---

## 📌 ملاحظات | Notes & next steps

- Run `flutter analyze` and `flutter test` after changing dependencies, then build and test both supported platforms.
- **Background ringing:** when the app is killed, an incoming call arrives as a high-priority push notification. For a native full-screen call UI (CallKit / ConnectionService), add `flutter_callkit_incoming` and handle `data.type == "call"` in `firebaseMessagingBackgroundHandler`.
- **Android notification channels:** the functions target channels `messages` and `calls`. Create them at startup (e.g. with `flutter_local_notifications`) to customise sound/importance; otherwise Android uses the default channel.
- **Encryption:** data is encrypted in transit and at rest by Firebase, and access is enforced by security rules. Messages are **not** end-to-end encrypted.
- **Stories visibility:** any signed-in user can read active stories (filtering to contacts happens in the client). Tighten in `firestore.rules` if you need stricter privacy.
- **Localisation:** UI strings are English; Arabic text renders with IBM Plex Sans Arabic. For a full Arabic UI add `flutter_localizations` + ARB files and switch the remaining left/right paddings to `EdgeInsetsDirectional`.
