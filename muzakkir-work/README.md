# Muzakkir (Syed) Work — Mobile UI & Client Integration

This folder contains Syed Muzakkir's completed client deliverables for the **Digital Memory Assistant**.

---

## Deliverables & Architecture

- **Flutter Client Architecture:** Built with `flutter_riverpod` state management and `dio` HTTP client.
- **Screen 1 (System Health & Server Configuration):**
  - Probes `GET /health` with real-time millisecond roundtrip latency tracking.
  - Interactive **Server Configuration Dialog** with URL validation and presets:
    - Localhost (`http://127.0.0.1:8000`)
    - Android Emulator (`http://10.0.2.2:8000`)
    - Custom LAN / Wi-Fi IP address
  - Prominent visual status banners:
    - `Backend & DB Connected` (FastAPI + pgvector fully operational)
    - `Backend Connected (DB Disconnected)` (FastAPI alive, PostgreSQL container offline)
    - `Backend Disconnected` (Network error / server offline with user-friendly diagnostics)
  - Live server metadata (API Version, Environment, Target URL).
- **Screen 2 (Semantic Memory Retrieval & Document Ingestion):**
  - **Multi-Format Document Upload:** Integrated file picker supporting `.pdf`, `.docx`, `.txt`, `.png`, `.jpg`, `.jpeg` with Web (`bytes`) and native (`path`/`readStream`) support.
  - **Live Multipart Upload:** Submits documents to `POST /api/v1/memories/upload`, extracting chunks and storing 384-dimensional embeddings (`BAAI/bge-small-en-v1.5`) in pgvector.
  - **Preset Query Chips:** Quick-select chips for demonstration (`"What is Banker's algorithm?"`, `"What did I learn about deadlock prevention?"`, `"How does Dijkstra's algorithm work in link state routing?"`).
  - **pgvector Cosine Similarity Match Cards:** Renders retrieved chunks with document title, page number / chunk index badge, exact decimal score, match percentage, and styled quoted content.
  - **Grounding & Zero False-Positive Handling:** Clean notification when no chunks exceed the similarity threshold.
- **Screen 3 (Stored Documents & Memory Management):**
  - Dedicated **Memories** screen connecting to `GET /api/v1/memories`.
  - Displays document cards with file format badges (PDF, DOCX, TXT, IMAGE), size, processing status, and upload dates.
  - Document deletion with confirmation dialog via `DELETE /api/v1/memories/{id}` and SnackBar error surfacing.
  - Awaited pull-to-refresh and empty-state guidance.
- **Testing Suite:** Model, error-formatting, Riverpod/Dio provider, upload regression, and widget tests under `mobile/test/`.

---

## Verified Build & Run Targets

- **Verified on this machine:**
  - **Chrome / Web:** `flutter run -d chrome` and `flutter build web`
- **Scaffolding included (requires local native SDKs; not compiled on this machine):**
  - **Android (`android/`):** Requires Android Studio / Android SDK (`flutter build apk --debug`). Auto-detects `http://10.0.2.2:8000` on Android emulators.
  - **Windows Desktop (`windows/`):** Requires Visual Studio with "Desktop development with C++" (`flutter build windows`).

```powershell
cd muzakkir-work\mobile
flutter pub get
flutter run -d chrome
```

To override the backend URL at launch:

```powershell
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

---

## Demo Checklist (Before Every Review)

1. **Start PostgreSQL + pgvector** (Docker Desktop must be running):
   ```powershell
   docker run -d --name dma-postgres -p 5432:5432 -e POSTGRES_USER=dma -e POSTGRES_PASSWORD=dma_local_dev_only -e POSTGRES_DB=digital_memory pgvector/pgvector:pg16
   # Or if the container already exists:
   docker start dma-postgres
   ```
2. **Create `backend/.env`** from the template (if not already present):
   ```powershell
   Copy-Item backend\.env.example backend\.env
   ```
3. **Run database migrations (applies 384-dim pgvector schema):**
   ```powershell
   cd backend
   .\.venv\Scripts\alembic.exe upgrade head
   ```
4. **Install Tesseract OCR on Windows** *(required only if demoing `.png` / `.jpg` image uploads)*:
   ```powershell
   winget install UB-Mannheim.TesseractOCR
   ```
   Ensure `C:\Program Files\Tesseract-OCR` is on your Windows `PATH` and open a new terminal so `tesseract --version` succeeds.
5. **Start the FastAPI backend:**
   ```powershell
   cd backend
   .\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 127.0.0.1 --port 8000
   ```
6. **Launch the Flutter web client:**
   ```powershell
   cd muzakkir-work\mobile
   flutter pub get
   flutter run -d chrome
   ```

---

## Live Backup & Review Resources

- **Review Presentation Guide:** [REVIEW_PRESENTATION_GUIDE.md](file:///s:/GIT/digital-memory-assistant/muzakkir-work/REVIEW_PRESENTATION_GUIDE.md) (60-second live demo script + evaluator Q&A answers).
- **Pre-Demo / Pre-Commit Verification:** [CHECKLIST.md](file:///s:/GIT/digital-memory-assistant/muzakkir-work/CHECKLIST.md).
- **Interactive Swagger UI:** [http://127.0.0.1:8000/docs](http://127.0.0.1:8000/docs)
- **Health Check Endpoint:** [http://127.0.0.1:8000/health](http://127.0.0.1:8000/health)
