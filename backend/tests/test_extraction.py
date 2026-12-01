import io
from pathlib import Path
from unittest.mock import patch

import pytesseract
import pytest
from PIL import Image

from backend.services.extraction import OcrUnavailableError, extract_chunks


def test_image_extraction_missing_tesseract_raises_actionable_error(
    tmp_path: Path,
) -> None:
    img_path = tmp_path / "sample.png"
    buf = io.BytesIO()
    Image.new("RGB", (10, 10), color="white").save(buf, format="PNG")
    img_path.write_bytes(buf.getvalue())

    with (
        patch(
            "pytesseract.image_to_string",
            side_effect=pytesseract.TesseractNotFoundError(),
        ),
        pytest.raises(
            OcrUnavailableError, match="winget install UB-Mannheim.TesseractOCR"
        ),
    ):
        extract_chunks(img_path, "IMAGE")
