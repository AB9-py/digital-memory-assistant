# Pre-Demo & Pre-Commit Verification Checklist

Run these commands from the repository root (`s:\GIT\digital-memory-assistant`) before every commit or review presentation:

## 1. Flutter Mobile / Web Client (`muzakkir-work/mobile`)

```powershell
cd muzakkir-work\mobile
flutter analyze --no-pub
flutter test --no-pub
flutter build web --no-pub
```

## 2. FastAPI Backend (`backend`)

```powershell
cd backend
.\.venv\Scripts\pytest.exe
.\.venv\Scripts\ruff.exe check .
```

## 3. Git Hygiene

```powershell
git status
```
Confirm no `.env`, `uploads/`, `local.properties`, or `GeneratedPluginRegistrant.java` files are tracked.

## 4. Live Review Startup Order

1. Start Docker Desktop & PostgreSQL (`docker start dma-postgres` or `docker run ... pgvector/pgvector:pg16`).
2. Ensure `backend\.env` exists (`Copy-Item backend\.env.example backend\.env`).
3. Apply DB migrations: `cd backend && .\.venv\Scripts\alembic.exe upgrade head`.
4. Verify Tesseract OCR (for image uploads): `tesseract --version`.
5. Start backend: `cd backend && .\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 127.0.0.1 --port 8000`.
6. Start Flutter Web UI: `cd muzakkir-work\mobile && flutter run -d chrome`.
