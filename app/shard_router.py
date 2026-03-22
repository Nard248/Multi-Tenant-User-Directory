"""
Application-level shard router.

Routes queries to the correct database shard based on tenant_id.
Strategy: deterministic modulo hashing — tenant_id % NUM_SHARDS.
"""

import psycopg2
from config import (
    SHARDS, NUM_SHARDS,
    DB_USER, DB_PASSWORD,
    PRIMARY_HOST, PRIMARY_PORT,
    REPLICA_HOST, REPLICA_PORT,
)


def shard_for_tenant(tenant_id: int) -> str:
    """Return the shard database name for a given tenant."""
    return SHARDS[tenant_id % NUM_SHARDS]


def get_connection(tenant_id: int, read_only: bool = False):
    """
    Get a database connection routed to the correct shard and node.

    - Shard selection:  tenant_id % NUM_SHARDS  → database name
    - Node selection:   read_only=True → replica, else → primary
    """
    dbname = shard_for_tenant(tenant_id)
    host = REPLICA_HOST if read_only else PRIMARY_HOST
    port = REPLICA_PORT if read_only else PRIMARY_PORT

    return psycopg2.connect(
        dbname=dbname,
        user=DB_USER,
        password=DB_PASSWORD,
        host=host,
        port=port,
    )
