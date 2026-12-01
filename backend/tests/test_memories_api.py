import io
import uuid
from collections.abc import AsyncIterator
from datetime import UTC, datetime
from pathlib import Path
from unittest.mock import AsyncMock, patch

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from pypdf import PdfWriter
from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject

from backend.config import settings
from backend.database import get_db
from backend.main import app
from backend.models.memory import Memory
from backend.schemas.chunk import ChunkSearchResult
from backend.schemas.memory import MemoryStatus

client = TestClient(app)


async def _override_get_db() -> AsyncIterator[None]:
    yield None


def _build_pdf_with_text(text: str) -> bytes:
    writer = PdfWriter()
    page = writer.add_blank_page(width=612, height=792)
    font = DictionaryObject(
        {
            NameObject("/Type"): NameObject("/Font"),
            NameObject("/Subtype"): NameObject("/Type1"),
            NameObject("/BaseFont"): NameObject("/Helvetica"),
        }
    )
    page[NameObject("/Resources")] = DictionaryObject(
        {NameObject("/Font"): DictionaryObject({NameObject("/F1"): font})}
    )
    stream = DecodedStreamObject()
    stream.set_data(f"BT /F1 12 Tf 72 720 Td ({text}) Tj ET".encode())
    page[NameObject("/Contents")] = writer._add_object(stream)
    buf = io.BytesIO()
    writer.write(buf)
    return buf.getvalue()


def test_api_search_endpoint() -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()
    chunk_id = uuid.uuid4()

    mock_result = [
        ChunkSearchResult(
            chunk_id=chunk_id,
            memory_id=memory_id,
            original_filename="OS_Unit_3.pdf",
            content="Banker's algorithm is a deadlock avoidance algorithm.",
            page_number=5,
            chunk_index=2,
            similarity_score=0.94,
            chunk_metadata={"section": "Deadlocks"},
        )
    ]

    with patch(
        "backend.api.memories.retrieval_service.search_memories",
        new_callable=AsyncMock,
    ) as mock_search:
        mock_search.return_value = mock_result

        response = client.post(
            "/api/v1/memories/search",
            json={
                "query": "Banker algorithm deadlock avoidance",
                "user_id": str(user_id),
                "top_k": 3,
                "min_similarity": 0.5,
            },
        )

        assert response.status_code == 200
        data = response.json()
        assert data["query"] == "Banker algorithm deadlock avoidance"
        assert data["total_results"] == 1
        assert len(data["results"]) == 1
        assert data["results"][0]["original_filename"] == "OS_Unit_3.pdf"
        assert data["results"][0]["similarity_score"] == 0.94


def test_api_ingest_endpoint() -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()
    now = datetime.now(UTC)

    mock_memory = Memory(
        id=memory_id,
        user_id=user_id,
        original_filename="notes.txt",
        file_type="TEXT",
        file_path="/uploads/notes.txt",
        file_size_bytes=128,
        status=MemoryStatus.PROCESSED.value,
        meta_info={},
        created_at=now,
        updated_at=now,
    )

    with patch(
        "backend.api.memories.memory_service.ingest_memory_with_chunks",
        new_callable=AsyncMock,
    ) as mock_ingest:
        mock_ingest.return_value = mock_memory

        response = client.post(
            "/api/v1/memories/ingest",
            json={
                "user_id": str(user_id),
                "original_filename": "notes.txt",
                "file_type": "TEXT",
                "file_path": "/uploads/notes.txt",
                "file_size_bytes": 128,
                "chunks": [
                    {
                        "chunk_index": 0,
                        "content": "First line of notes.",
                        "page_number": 1,
                    }
                ],
            },
        )

        assert response.status_code == 201
        data = response.json()
        assert data["id"] == str(memory_id)
        assert data["original_filename"] == "notes.txt"
        assert data["status"] == "processed"


def test_api_list_memories_endpoint() -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()
    now = datetime.now(UTC)

    mock_memory = Memory(
        id=memory_id,
        user_id=user_id,
        original_filename="lecture.pdf",
        file_type="PDF",
        file_path="/uploads/lecture.pdf",
        file_size_bytes=2048,
        status=MemoryStatus.PROCESSED.value,
        meta_info={},
        created_at=now,
        updated_at=now,
    )

    with patch(
        "backend.api.memories.memory_service.list_memories",
        new_callable=AsyncMock,
    ) as mock_list:
        mock_list.return_value = (1, [mock_memory])

        response = client.get(f"/api/v1/memories?user_id={user_id}")

        assert response.status_code == 200
        data = response.json()
        assert data["total"] == 1
        assert len(data["items"]) == 1
        assert data["items"][0]["original_filename"] == "lecture.pdf"


def test_api_delete_memory_endpoint() -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()

    with patch(
        "backend.api.memories.memory_service.delete_memory",
        new_callable=AsyncMock,
    ) as mock_delete:
        mock_delete.return_value = True

        response = client.delete(f"/api/v1/memories/{memory_id}?user_id={user_id}")

        assert response.status_code == 200
        assert response.json() == {"deleted": True}


def test_api_delete_memory_not_found() -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()

    with patch(
        "backend.api.memories.memory_service.delete_memory",
        new_callable=AsyncMock,
    ) as mock_delete:
        mock_delete.return_value = False

        response = client.delete(f"/api/v1/memories/{memory_id}?user_id={user_id}")

        assert response.status_code == 404


def test_api_upload_valid_txt_file(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()
    now = datetime.now(UTC)
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db

    try:
        with patch(
            "backend.api.memories.memory_service.ingest_memory_with_chunks",
            new_callable=AsyncMock,
        ) as mock_ingest:
            mock_ingest.side_effect = lambda _db, payload: Memory(
                id=memory_id,
                user_id=payload.user_id,
                original_filename=payload.original_filename,
                file_type=payload.file_type,
                file_path=payload.file_path,
                file_size_bytes=payload.file_size_bytes,
                status=MemoryStatus.PROCESSED.value,
                meta_info={},
                created_at=now,
                updated_at=now,
            )

            response = client.post(
                f"/api/v1/memories/upload?user_id={user_id}",
                files={
                    "file": (
                        "notes.txt",
                        b"Banker algorithm checks safe resource allocation.",
                        "text/plain",
                    )
                },
            )

        assert response.status_code == 201
        data = response.json()
        assert data["original_filename"] == "notes.txt"
        assert data["file_type"] == "TEXT"
        assert data["status"] == "processed"
        ingested_payload = mock_ingest.call_args.args[1]
        assert len(ingested_payload.chunks) == 1
        assert "Banker algorithm" in ingested_payload.chunks[0].content
    finally:
        app.dependency_overrides.clear()


def test_api_upload_valid_pdf_file(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    memory_id = uuid.uuid4()
    now = datetime.now(UTC)
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db
    pdf_bytes = _build_pdf_with_text("Deadlock prevention avoids circular wait")

    try:
        with patch(
            "backend.api.memories.memory_service.ingest_memory_with_chunks",
            new_callable=AsyncMock,
        ) as mock_ingest:
            mock_ingest.side_effect = lambda _db, payload: Memory(
                id=memory_id,
                user_id=payload.user_id,
                original_filename=payload.original_filename,
                file_type=payload.file_type,
                file_path=payload.file_path,
                file_size_bytes=payload.file_size_bytes,
                status=MemoryStatus.PROCESSED.value,
                meta_info={},
                created_at=now,
                updated_at=now,
            )

            response = client.post(
                f"/api/v1/memories/upload?user_id={user_id}",
                files={"file": ("lecture.pdf", pdf_bytes, "application/pdf")},
            )

        assert response.status_code == 201
        data = response.json()
        assert data["original_filename"] == "lecture.pdf"
        assert data["file_type"] == "PDF"
        ingested_payload = mock_ingest.call_args.args[1]
        assert len(ingested_payload.chunks) >= 1
        assert ingested_payload.chunks[0].page_number == 1
    finally:
        app.dependency_overrides.clear()


def test_api_upload_empty_file_returns_422(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db

    try:
        response = client.post(
            f"/api/v1/memories/upload?user_id={user_id}",
            files={"file": ("empty.txt", b"", "text/plain")},
        )
        assert response.status_code == 422
        assert response.json()["detail"] == "Uploaded file is empty."
    finally:
        app.dependency_overrides.clear()


def test_api_upload_unsupported_type_returns_422(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db

    try:
        response = client.post(
            f"/api/v1/memories/upload?user_id={user_id}",
            files={"file": ("script.exe", b"MZ...", "application/octet-stream")},
        )
        assert response.status_code == 422
        assert "Unsupported file type '.exe'" in response.json()["detail"]
    finally:
        app.dependency_overrides.clear()


def test_api_upload_extraction_failure_returns_422_and_cleans_up(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db

    try:
        response = client.post(
            f"/api/v1/memories/upload?user_id={user_id}",
            files={"file": ("corrupt.pdf", b"not-a-valid-pdf", "application/pdf")},
        )
        assert response.status_code == 422
        assert response.json()["detail"].startswith("Text extraction failed:")
        assert list(tmp_path.iterdir()) == []
    finally:
        app.dependency_overrides.clear()


def test_api_upload_missing_tesseract_returns_actionable_422(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    user_id = uuid.uuid4()
    monkeypatch.setattr(settings, "UPLOAD_DIR", tmp_path)
    app.dependency_overrides[get_db] = _override_get_db

    buf = io.BytesIO()
    Image.new("RGB", (8, 8), color="white").save(buf, format="PNG")

    try:
        with patch(
            "pytesseract.image_to_string",
            side_effect=__import__("pytesseract").TesseractNotFoundError(),
        ):
            response = client.post(
                f"/api/v1/memories/upload?user_id={user_id}",
                files={"file": ("scan.png", buf.getvalue(), "image/png")},
            )

        assert response.status_code == 422
        assert "winget install UB-Mannheim.TesseractOCR" in response.json()["detail"]
        assert list(tmp_path.iterdir()) == []
    finally:
        app.dependency_overrides.clear()
