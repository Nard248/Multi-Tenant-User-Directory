"""
Read/Write router for primary-replica topology.

All writes go to the primary node.
Heavy reads (analytics, reports) go to the read replica.
"""

import psycopg2
from config import (
    DB_USER, DB_PASSWORD,
    PRIMARY_HOST, PRIMARY_PORT,
    REPLICA_HOST, REPLICA_PORT,
)


def get_primary_connection(dbname: str):
    """Connect to the primary (read-write) node."""
    return psycopg2.connect(
        dbname=dbname, user=DB_USER, password=DB_PASSWORD,
        host=PRIMARY_HOST, port=PRIMARY_PORT,
    )


def get_replica_connection(dbname: str):
    """Connect to the replica (read-only) node."""
    return psycopg2.connect(
        dbname=dbname, user=DB_USER, password=DB_PASSWORD,
        host=REPLICA_HOST, port=REPLICA_PORT,
    )


def is_replica(conn) -> bool:
    """Check whether a connection points to a replica (standby) node."""
    with conn.cursor() as cur:
        cur.execute("SELECT pg_is_in_recovery();")
        return cur.fetchone()[0]
