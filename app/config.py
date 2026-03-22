"""
Database and Redis connection configuration.

Shard map: each shard is a separate PostgreSQL database on the same instance.
Replication: primary (port 5432) and replica (port 5433) share all shard databases.
"""

DB_USER = "postgres"
DB_PASSWORD = "CSE2026"
PRIMARY_HOST = "localhost"
PRIMARY_PORT = 5440
REPLICA_HOST = "localhost"
REPLICA_PORT = 5441

# Shard definitions — each entry is a database name on the PostgreSQL instance
SHARDS = ["shard_0", "shard_1"]
NUM_SHARDS = len(SHARDS)

REDIS_HOST = "localhost"
REDIS_PORT = 6379
SESSION_TTL_SECONDS = 1800
