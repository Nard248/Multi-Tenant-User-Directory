-- ============================================================
-- Multi-Tenant User Directory — Schema Initialization
-- Creates identical schemas on two shards (shard_0, shard_1)
-- ============================================================

CREATE DATABASE shard_0;
CREATE DATABASE shard_1;

-- ======================== SHARD 0 ========================
\c shard_0

CREATE TABLE tenants (
    id          INTEGER PRIMARY KEY,
    name        VARCHAR(255) NOT NULL,
    plan        VARCHAR(50)  NOT NULL DEFAULT 'basic',
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW()
);

CREATE TABLE users (
    id          SERIAL PRIMARY KEY,
    tenant_id   INTEGER      NOT NULL REFERENCES tenants(id),
    email       VARCHAR(255) NOT NULL,
    name        VARCHAR(255) NOT NULL,
    role        VARCHAR(50)  NOT NULL DEFAULT 'member',
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, email)
);

CREATE TABLE billing_accounts (
    id          SERIAL PRIMARY KEY,
    tenant_id   INTEGER        NOT NULL UNIQUE REFERENCES tenants(id),
    balance     DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    created_at  TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE TABLE invoices (
    id                  SERIAL PRIMARY KEY,
    billing_account_id  INTEGER        NOT NULL REFERENCES billing_accounts(id),
    tenant_id           INTEGER        NOT NULL,
    amount              DECIMAL(12, 2) NOT NULL,
    status              VARCHAR(20)    NOT NULL DEFAULT 'pending',
    due_date            DATE           NOT NULL,
    created_at          TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE TABLE payments (
    id          SERIAL PRIMARY KEY,
    invoice_id  INTEGER        NOT NULL REFERENCES invoices(id),
    tenant_id   INTEGER        NOT NULL,
    amount      DECIMAL(12, 2) NOT NULL,
    method      VARCHAR(50)    NOT NULL,
    paid_at     TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_tenant       ON users(tenant_id);
CREATE INDEX idx_invoices_tenant    ON invoices(tenant_id);
CREATE INDEX idx_payments_tenant    ON payments(tenant_id);

-- ======================== SHARD 1 ========================
\c shard_1

CREATE TABLE tenants (
    id          INTEGER PRIMARY KEY,
    name        VARCHAR(255) NOT NULL,
    plan        VARCHAR(50)  NOT NULL DEFAULT 'basic',
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW()
);

CREATE TABLE users (
    id          SERIAL PRIMARY KEY,
    tenant_id   INTEGER      NOT NULL REFERENCES tenants(id),
    email       VARCHAR(255) NOT NULL,
    name        VARCHAR(255) NOT NULL,
    role        VARCHAR(50)  NOT NULL DEFAULT 'member',
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, email)
);

CREATE TABLE billing_accounts (
    id          SERIAL PRIMARY KEY,
    tenant_id   INTEGER        NOT NULL UNIQUE REFERENCES tenants(id),
    balance     DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    created_at  TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE TABLE invoices (
    id                  SERIAL PRIMARY KEY,
    billing_account_id  INTEGER        NOT NULL REFERENCES billing_accounts(id),
    tenant_id           INTEGER        NOT NULL,
    amount              DECIMAL(12, 2) NOT NULL,
    status              VARCHAR(20)    NOT NULL DEFAULT 'pending',
    due_date            DATE           NOT NULL,
    created_at          TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE TABLE payments (
    id          SERIAL PRIMARY KEY,
    invoice_id  INTEGER        NOT NULL REFERENCES invoices(id),
    tenant_id   INTEGER        NOT NULL,
    amount      DECIMAL(12, 2) NOT NULL,
    method      VARCHAR(50)    NOT NULL,
    paid_at     TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_tenant       ON users(tenant_id);
CREATE INDEX idx_invoices_tenant    ON invoices(tenant_id);
CREATE INDEX idx_payments_tenant    ON payments(tenant_id);
