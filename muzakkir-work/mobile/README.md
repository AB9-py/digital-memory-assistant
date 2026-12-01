# Digital Memory Assistant Mobile

Flutter client for the Digital Memory Assistant FastAPI backend.

## Local Setup

```bash
cd muzakkir-work/mobile
flutter pub get
flutter run -d chrome
```

The default Android emulator API base URL is `http://10.0.2.2:8000`.
For Web, iOS simulator, macOS, or Windows, the app uses `http://127.0.0.1:8000`.

You can override the base URL dynamically in the Health screen settings dialog or via command line:

```bash
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

## Implemented Client Features & Endpoints

- **Health Screen:** Calls `GET /health`, measures latency, shows backend/DB connection status, and provides an interactive server URL configuration dialog.
- **Search & Upload Screen:**
  - Picks `.pdf`, `.txt`, `.docx`, `.png`, `.jpg`, `.jpeg` files (`withData: true` for Web compatibility) and submits multipart uploads to `POST /api/v1/memories/upload?user_id=...`.
  - Executes semantic vector retrieval via `POST /api/v1/memories/search` and displays ranked chunks with similarity scores and page/chunk citations.
- **Memories Screen:** Lists stored documents via `GET /api/v1/memories?user_id=...`, supports pull-to-refresh, and deletes documents via `DELETE /api/v1/memories/{id}?user_id=...`.
