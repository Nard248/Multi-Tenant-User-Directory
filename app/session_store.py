"""
Redis-backed session store for fast user session lookups.

Sessions are ephemeral and read-heavy — a perfect fit for a key-value store
rather than the ACID-compliant relational database.
"""

import json
import redis
from config import REDIS_HOST, REDIS_PORT, SESSION_TTL_SECONDS

_client = redis.Redis(host=REDIS_HOST, port=REDIS_PORT, decode_responses=True)


def create_session(token: str, user_id: int, tenant_id: int, role: str) -> None:
    """Store a new session with automatic expiry."""
    data = json.dumps({"user_id": user_id, "tenant_id": tenant_id, "role": role})
    _client.setex(f"session:{token}", SESSION_TTL_SECONDS, data)


def get_session(token: str) -> dict | None:
    """Retrieve session data, or None if expired / missing."""
    raw = _client.get(f"session:{token}")
    return json.loads(raw) if raw else None


def delete_session(token: str) -> None:
    """Explicitly invalidate a session (logout)."""
    _client.delete(f"session:{token}")


def session_ttl(token: str) -> int:
    """Return remaining TTL in seconds (-1 if no expiry, -2 if missing)."""
    return _client.ttl(f"session:{token}")
