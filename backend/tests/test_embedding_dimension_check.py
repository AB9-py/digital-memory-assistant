from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock

import pytest
from sqlalchemy.exc import OperationalError

from backend.config import Settings
from backend.services.embedding import (
    DeterministicEmbeddingProvider,
    validate_embedding_configuration,
)


def test_default_config_matches_migration_0002() -> None:
    """Default Settings without .env must align with 384-dim migration 0002."""
    cfg = Settings(_env_file=None)
    assert cfg.EMBEDDING_DIM == 384
    assert cfg.EMBEDDING_PROVIDER == "local"
    assert cfg.EMBEDDING_MODEL == "BAAI/bge-small-en-v1.5"


@pytest.mark.anyio
async def test_validate_embedding_fails_on_provider_dimension_mismatch() -> None:
    mismatched_provider = DeterministicEmbeddingProvider(dimension=1536)

    with pytest.raises(RuntimeError, match="produced 1536-dim vectors"):
        await validate_embedding_configuration(
            provider=mismatched_provider,
            configured_dim=384,
            model_column_dim=384,
        )


@pytest.mark.anyio
async def test_validate_embedding_fails_on_orm_column_mismatch() -> None:
    provider = DeterministicEmbeddingProvider(dimension=384)

    with pytest.raises(RuntimeError, match=r"ORM Chunk\.embedding dimension"):
        await validate_embedding_configuration(
            provider=provider,
            configured_dim=384,
            model_column_dim=1536,
        )


def _mock_db_engine(*, formatted_type: str | None = None, fail_connect: bool = False):
    mock_conn = AsyncMock()
    mock_conn.execute.return_value = SimpleNamespace(
        scalar_one_or_none=lambda: formatted_type
    )

    connect_ctx = AsyncMock()
    if fail_connect:
        connect_ctx.__aenter__.side_effect = OperationalError("stmt", {}, Exception("down"))
    else:
        connect_ctx.__aenter__.return_value = mock_conn
    connect_ctx.__aexit__.return_value = False

    engine = MagicMock()
    engine.connect.return_value = connect_ctx
    return engine


@pytest.mark.anyio
async def test_validate_embedding_fails_on_db_column_mismatch() -> None:
    provider = DeterministicEmbeddingProvider(dimension=384)
    engine = _mock_db_engine(formatted_type="vector(1536)")

    with pytest.raises(RuntimeError, match=r"chunks\.embedding is vector\(1536\)"):
        await validate_embedding_configuration(
            db_engine=engine,
            provider=provider,
            configured_dim=384,
            model_column_dim=384,
        )


@pytest.mark.anyio
async def test_validate_embedding_succeeds_when_matching_or_db_offline() -> None:
    provider = DeterministicEmbeddingProvider(dimension=384)

    ok_engine = _mock_db_engine(formatted_type="vector(384)")
    await validate_embedding_configuration(
        db_engine=ok_engine,
        provider=provider,
        configured_dim=384,
        model_column_dim=384,
    )

    offline_engine = _mock_db_engine(fail_connect=True)
    await validate_embedding_configuration(
        db_engine=offline_engine,
        provider=provider,
        configured_dim=384,
        model_column_dim=384,
    )
