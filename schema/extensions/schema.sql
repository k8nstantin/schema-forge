CREATE SCHEMA extensions AUTHORIZATION cortex_owner;

COMMENT ON SCHEMA extensions IS 'the PostgreSQL extensions the store requires, kept apart from every owner''s tables: pgvector, whose vector type the knowledge''s passages use (decisions pgvector-bundled and knowledge-vectors)';

GRANT USAGE ON SCHEMA extensions TO PUBLIC;
