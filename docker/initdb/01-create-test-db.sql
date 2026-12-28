-- Runs once on first initialization of the data directory.
-- The user database (shuzhi) is created by POSTGRES_DB; tests/demo get shuzhi_test.
SELECT 'CREATE DATABASE shuzhi_test OWNER shuzhi'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'shuzhi_test')\gexec
