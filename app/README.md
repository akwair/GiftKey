# GiftKey App

Flutter client for collecting gift clues, following asynchronous recommendation progress, browsing results, and maintaining local favorites, stories, and reminders.

Run tests and static analysis from this directory:

```powershell
flutter test
flutter analyze
```

Select the backend at build or run time:

```powershell
flutter run --dart-define=GIFTKEY_API_BASE_URL=http://127.0.0.1:8787
```

## Gift advisor

The app generates and persists an anonymous device UUID, then uses it to isolate recipients, conversations, and confirmed memory. The Advisor tab supports recipient selection, persistent sessions, visible plan/tool progress, source URLs, and explicit remember/dismiss controls. Imported transcripts are sent only as ephemeral run context.