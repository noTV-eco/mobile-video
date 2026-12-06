# noemt Video Mobile (`dev.noemt.noemt_video`)

Dedicated Flutter mobile app (Android & iOS, adaptive phone & tablet layouts) for **noTV Video** with subscriptions, native video playback, local notifications, and automatic YouTube watch-history sync.

- **Package ID**: `dev.noemt.noemt_video`
- **Runtime**: Flutter (`material_ui`, adaptive breakpoints)
- **Requires**: `sso`, `video`, `design`

## Features

- **Adaptive Phone & Tablet UI**: Bottom navigation on phones; persistent navigation rail & multi-column grid on tablets.
- **No-Ad Native Playback**: Streams YouTube feeds and playlists extracted server-side by `video` (`https://media.noemt.dev/app/api/*`).
- **YouTube Watch-History Sync**: Playback progress periodically pings `POST /app/api/youtube/watch-history` (`video` -> `browser-sandbox`) so your personal YouTube recommendations stay up to date.
- **Notifications**: Uses `flutter_local_notifications` for channel updates and background playback alerts.

## Hooking & Auth

- **SSO Login**: Signs into `https://account.noemt.dev/sso/login` (`noemt_sso` cookie) and uses `sso` session verification across all API calls to `media.noemt.dev/app/api/*`.

## Build & Verify

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug      # Android
flutter build ios --no-codesign # iOS (macOS)
```
