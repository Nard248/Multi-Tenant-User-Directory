"""
Multi-Tenant User Directory Demonstration

  1. Shard routing    — tenant_id determines which database shard is used
  2. ACID transaction — atomic billing flow with rollback on failure
  3. Read replication — analytics queries hit the replica, not the primary
  4. Redis sessions   — fast session create / lookup / expiry
"""

import sys
import time
import uuid
from datetime import date, timedelta

import psycopg2

from config import SHARDS
from shard_router import shard_for_tenant, get_connection
from read_write_router import get_replica_connection, is_replica
from session_store import create_session, get_session, delete_session, session_ttl


def cleanup_shards():
    for shard in SHARDS:
        conn = psycopg2.connect(
            dbname=shard, user="postgres", password="CSE2026",
            host="localhost", port=5440,
        )
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute("DELETE FROM payments;")
            cur.execute("DELETE FROM invoices;")
            cur.execute("DELETE FROM billing_accounts;")
            cur.execute("DELETE FROM users;")
            cur.execute("DELETE FROM tenants;")
        conn.close()


def demo_shard_routing():
    print("\n 1.SHARD ROUTING")

    tenants = [
        (1, "Onex",      "enterprise"),
        (2, "Krips",     "business"),
        (3, "ArmSoft",   "basic"),
        (4, "SoloLearn", "enterprise"),
    ]

    for tid, name, plan in tenants:
        shard = shard_for_tenant(tid)
        conn = get_connection(tid)
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute(
                "INSERT INTO tenants (id, name, plan) VALUES (%s, %s, %s)",
                (tid, name, plan),
            )
            cur.execute(
                "INSERT INTO users (tenant_id, email, name, role) VALUES (%s, %s, %s, 'admin')",
                (tid, f"admin@{name.lower().replace(' ', '')}.com", f"{name} Admin"),
            )
            cur.execute(
                "INSERT INTO billing_accounts (tenant_id, balance) VALUES (%s, 0.00)",
                (tid,),
            )
        conn.close()
        print(f"Tenant {tid} ({name}) -> {shard}")

    print(f"Shard key: tenant_id % {len(SHARDS)}")


def demo_acid_transaction():
    print("\n 2. ACID TRANSACTIONS")

    tenant_id = 1
    conn = get_connection(tenant_id)

    # Successful atomic billing flow
    print("Running: create invoice -> record payment -> update balance")
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id FROM billing_accounts WHERE tenant_id = %s", (tenant_id,)
                )
                ba_id = cur.fetchone()[0]

                cur.execute(
                    "INSERT INTO invoices (billing_account_id, tenant_id, amount, status, due_date) "
                    "VALUES (%s, %s, %s, 'pending', %s) RETURNING id",
                    (ba_id, tenant_id, 250.00, date.today() + timedelta(days=30)),
                )
                inv_id = cur.fetchone()[0]

                cur.execute(
                    "INSERT INTO payments (invoice_id, tenant_id, amount, method) "
                    "VALUES (%s, %s, %s, 'credit_card')",
                    (inv_id, tenant_id, 250.00),
                )

                cur.execute(
                    "UPDATE invoices SET status = 'paid' WHERE id = %s", (inv_id,)
                )
                cur.execute(
                    "UPDATE billing_accounts SET balance = balance + %s WHERE id = %s",
                    (250.00, ba_id),
                )
        print("Transaction COMMITTED")
    except Exception as e:
        print(f"FAIL: {e}")
        sys.exit(1)

    with conn.cursor() as cur:
        cur.execute(
            "SELECT balance FROM billing_accounts WHERE tenant_id = %s", (tenant_id,)
        )
        balance = cur.fetchone()[0]
    print(f"Balance after payment: ${balance}")

    # Demonstrate rollback
    print("Simulating failed payment (triggers ROLLBACK)...")
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id FROM billing_accounts WHERE tenant_id = %s", (tenant_id,)
                )
                ba_id = cur.fetchone()[0]
                cur.execute(
                    "INSERT INTO invoices (billing_account_id, tenant_id, amount, status, due_date) "
                    "VALUES (%s, %s, %s, 'pending', %s) RETURNING id",
                    (ba_id, tenant_id, 999.99, date.today() + timedelta(days=30)),
                )
                cur.execute(
                    "UPDATE billing_accounts SET balance = balance + %s WHERE id = %s",
                    (999.99, ba_id),
                )
                raise ValueError("Payment gateway timeout")
    except ValueError:
        print("Transaction ROLLED BACK")

    with conn.cursor() as cur:
        cur.execute(
            "SELECT balance FROM billing_accounts WHERE tenant_id = %s", (tenant_id,)
        )
        balance = cur.fetchone()[0]
    print(f"Balance after rollback: ${balance} (unchanged)")
    conn.close()


def demo_read_replica():
    print("\n 3. READ REPLICA ROUTING ---")
    print("Waiting 2s for replication lag...")
    time.sleep(2)

    for shard in SHARDS:
        conn = get_replica_connection(shard)
        assert is_replica(conn), "Expected replica but got primary!"

        with conn.cursor() as cur:
            cur.execute("""
                SELECT t.name, COALESCE(SUM(p.amount), 0) AS revenue
                FROM tenants t
                LEFT JOIN billing_accounts ba ON ba.tenant_id = t.id
                LEFT JOIN invoices i ON i.billing_account_id = ba.id AND i.status = 'paid'
                LEFT JOIN payments p ON p.invoice_id = i.id
                GROUP BY t.name
                ORDER BY revenue DESC;
            """)
            rows = cur.fetchall()

        print(f"- {shard} query ran on REPLICA (pg_is_in_recovery=true)")
        for name, revenue in rows:
            print(f"  {name}: ${revenue:.2f}")
        conn.close()


def demo_redis_sessions():
    print("\n4. REDIS SESSION STORE ---")

    token = uuid.uuid4().hex
    create_session(token, user_id=1, tenant_id=1, role="admin")
    print(f"Session created: {token[:12]}...")

    data = get_session(token)
    print(f"Session retrieved: {data}")

    ttl = session_ttl(token)
    print(f"Session TTL: {ttl}s")

    delete_session(token)
    print(f"Session deleted: {get_session(token)}")


def main():
    print("Multi-Tenant User Directory Demo")
    cleanup_shards()
    demo_shard_routing()
    demo_acid_transaction()
    demo_read_replica()
    demo_redis_sessions()
    print("\n ALL DEMOS PASSED")


if __name__ == "__main__":
    main()
