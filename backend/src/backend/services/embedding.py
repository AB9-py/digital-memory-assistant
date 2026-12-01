import hashlib
import logging
import math
import re
from abc import ABC, abstractmethod
from typing import Any

import httpx
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncEngine

from backend.config import settings

logger = logging.getLogger(__name__)


class BaseEmbeddingProvider(ABC):
    """Abstract base class for vector embedding generation."""

    @abstractmethod
    async def embed_text(self, text: str) -> list[float]:
        """Generate vector embedding for a single text string."""

    @abstractmethod
    async def embed_batch(self, texts: list[str]) -> list[list[float]]:
        """Generate vector embeddings for a list of text strings."""


class DeterministicEmbeddingProvider(BaseEmbeddingProvider):
    """
    Deterministic pseudo-semantic embedding generator for testing and local dev.

    Generates unit-normalized float vectors using character and n-gram hash
    projections into the configured embedding dimension.
    """

    def __init__(self, dimension: int = settings.EMBEDDING_DIM) -> None:
        self.dimension = dimension

    def _generate_vector(self, text: str) -> list[float]:
        if not text:
            return [0.0] * self.dimension

        vector = [0.0] * self.dimension
        words = text.lower().split()
        for i, word in enumerate(words):
            word_hash = int(hashlib.sha256(word.encode("utf-8")).hexdigest(), 16)
            idx = word_hash % self.dimension
            weight = 1.0 / math.sqrt(i + 1)
            vector[idx] += weight

            for j in range(len(word) - 1):
                bigram = word[j : j + 2]
                bg_hash = int(hashlib.md5(bigram.encode("utf-8")).hexdigest(), 16)
                bg_idx = bg_hash % self.dimension
                vector[bg_idx] += 0.2

        magnitude = math.sqrt(sum(v * v for v in vector))
        if magnitude > 0:
            return [v / magnitude for v in vector]
        return vector

    async def embed_text(self, text: str) -> list[float]:
        return self._generate_vector(text)

    async def embed_batch(self, texts: list[str]) -> list[list[float]]:
        return [self._generate_vector(t) for t in texts]


class LocalEmbeddingProvider(BaseEmbeddingProvider):
    """
    Free, local semantic embeddings via sentence-transformers.
    No API key required. Model downloads once (~130 MB for bge-small).
    Default: BAAI/bge-small-en-v1.5 → 384-dim vectors.
    Set EMBEDDING_DIM=384 in .env when using this provider.
    """

    def __init__(self, model_name: str = "BAAI/bge-small-en-v1.5") -> None:
        from sentence_transformers import (
            SentenceTransformer,  # type: ignore[import-untyped]
        )

        self.model = SentenceTransformer(model_name)
        self.dimension: int = self.model.get_sentence_embedding_dimension() or 384

    async def embed_text(self, text: str) -> list[float]:
        return self.model.encode(text, normalize_embeddings=True).tolist()

    async def embed_batch(self, texts: list[str]) -> list[list[float]]:
        if not texts:
            return []
        return self.model.encode(texts, normalize_embeddings=True).tolist()


class OpenAIEmbeddingProvider(BaseEmbeddingProvider):
    """Generates vector embeddings using OpenAI's embeddings API."""

    def __init__(
        self,
        api_key: str,
        model: str = settings.EMBEDDING_MODEL,
        dimension: int = settings.EMBEDDING_DIM,
    ) -> None:
        self.api_key = api_key
        self.model = model
        self.dimension = dimension
        self.api_url = "https://api.openai.com/v1/embeddings"

    async def _call_api(self, input_payload: list[str]) -> list[list[float]]:
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
        }
        json_data: dict[str, Any] = {
            "input": input_payload,
            "model": self.model,
        }
        if "text-embedding-3" in self.model:
            json_data["dimensions"] = self.dimension

        async with httpx.AsyncClient(timeout=30.0) as client:
            response = await client.post(self.api_url, headers=headers, json=json_data)
            response.raise_for_status()
            data = response.json()
            sorted_data = sorted(data["data"], key=lambda item: item["index"])
            return [item["embedding"] for item in sorted_data]

    async def embed_text(self, text: str) -> list[float]:
        results = await self._call_api([text])
        return results[0]

    async def embed_batch(self, texts: list[str]) -> list[list[float]]:
        if not texts:
            return []
        return await self._call_api(texts)


_provider_instance: BaseEmbeddingProvider | None = None


def get_embedding_provider() -> BaseEmbeddingProvider:
    """Dependency / factory returning the configured embedding provider."""
    global _provider_instance
    if _provider_instance is None:
        provider = settings.EMBEDDING_PROVIDER.lower()
        if provider == "openai" and settings.OPENAI_API_KEY:
            _provider_instance = OpenAIEmbeddingProvider(
                api_key=settings.OPENAI_API_KEY,
                model=settings.EMBEDDING_MODEL,
                dimension=settings.EMBEDDING_DIM,
            )
            logger.info(
                "Initialized OpenAIEmbeddingProvider (%s)", settings.EMBEDDING_MODEL
            )
        elif provider == "local":
            _provider_instance = LocalEmbeddingProvider(
                model_name=settings.EMBEDDING_MODEL
            )
            logger.info(
                "Initialized LocalEmbeddingProvider (%s, dim=%s)",
                settings.EMBEDDING_MODEL,
                _provider_instance.dimension,
            )
        else:
            _provider_instance = DeterministicEmbeddingProvider(
                dimension=settings.EMBEDDING_DIM
            )
            logger.info(
                "Initialized DeterministicEmbeddingProvider (dim=%s)",
                settings.EMBEDDING_DIM,
            )
    return _provider_instance


def _parse_pgvector_dim(formatted_type: str | None) -> int | None:
    if not formatted_type:
        return None
    match = re.fullmatch(r"vector\((\d+)\)", formatted_type.strip())
    return int(match.group(1)) if match else None


async def validate_embedding_configuration(
    *,
    db_engine: AsyncEngine | None = None,
    provider: BaseEmbeddingProvider | None = None,
    configured_dim: int | None = None,
    model_column_dim: int | None = None,
) -> None:
    """
    Fail fast if EMBEDDING_DIM mismatches the SQLAlchemy model, live embedding
    provider output, or PostgreSQL pgvector column dimension.
    """
    from backend.models.chunk import Chunk

    expected_dim = configured_dim if configured_dim is not None else settings.EMBEDDING_DIM
    orm_dim = (
        model_column_dim
        if model_column_dim is not None
        else getattr(Chunk.embedding.type, "dim", None)
    )
    if orm_dim is not None and orm_dim != expected_dim:
        raise RuntimeError(
            f"ORM Chunk.embedding dimension ({orm_dim}) does not match "
            f"configured EMBEDDING_DIM ({expected_dim})."
        )

    active_provider = provider or get_embedding_provider()
    sample_vec = await active_provider.embed_text("dimension check")
    actual_dim = len(sample_vec)
    if actual_dim != expected_dim:
        raise RuntimeError(
            f"Embedding provider '{settings.EMBEDDING_PROVIDER}' produced "
            f"{actual_dim}-dim vectors, but EMBEDDING_DIM is configured as {expected_dim}."
        )

    if db_engine is None:
        return

    try:
        async with db_engine.connect() as conn:
            result = await conn.execute(
                text(
                    """
                    SELECT format_type(a.atttypid, a.atttypmod)
                    FROM pg_attribute a
                    JOIN pg_class c ON a.attrelid = c.oid
                    JOIN pg_namespace n ON c.relnamespace = n.oid
                    WHERE n.nspname = 'public'
                      AND c.relname = 'chunks'
                      AND a.attname = 'embedding'
                      AND NOT a.attisdropped
                    """
                )
            )
            formatted_type = result.scalar_one_or_none()
    except (SQLAlchemyError, OSError) as exc:
        logger.warning(
            "Skipping DB pgvector dimension check (database unreachable): %s", exc
        )
        return

    db_dim = _parse_pgvector_dim(formatted_type)
    if db_dim is not None and db_dim != expected_dim:
        raise RuntimeError(
            f"Database column chunks.embedding is vector({db_dim}), which does not "
            f"match configured EMBEDDING_DIM={expected_dim}. Run 'alembic upgrade head' "
            f"or update EMBEDDING_DIM in .env."
        )
