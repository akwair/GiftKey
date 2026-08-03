# GiftKey

GiftKey is split into two parts:

- `server/`: Fastify backend
- `app/`: Flutter client

## Start the project

Run the backend first:

```powershell
cd server
copy .env.example .env
npm install
npm run dev
```

The server listens on `http://127.0.0.1:8787` by default.

Then start the Flutter app in a second terminal:

```powershell
cd app
flutter pub get
flutter run --dart-define=GIFTKEY_API_BASE_URL=http://127.0.0.1:8787
```

## Optional preview

If you want the local web preview workflow:

```powershell
.\start_preview.ps1
```

## Test

Backend:

```powershell
cd server
npm test
npm run build
```

App:

```powershell
cd app
flutter test
flutter analyze
```
