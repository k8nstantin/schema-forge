-- cortex.read_scope_kinds: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.read_scope_kinds (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text NOT NULL,
    CONSTRAINT read_scope_kinds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scope_kinds_pkey PRIMARY KEY (id),
    CONSTRAINT read_scope_kinds_scope_kind_key UNIQUE (scope, kind),
    CONSTRAINT read_scope_kinds_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id),
    CONSTRAINT read_scope_kinds_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.read_scope_kinds IS 'the kinds a choice reads; none: every kind';

COMMENT ON COLUMN cortex.read_scope_kinds.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.read_scope_kinds.scope IS 'the choice';

COMMENT ON COLUMN cortex.read_scope_kinds.kind IS 'a kind, as cortex.object_kinds names it (mysql/table)';

CREATE INDEX read_scope_kinds_kind ON cortex.read_scope_kinds USING btree (kind);

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_kinds DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();

GRANT SELECT,INSERT ON TABLE cortex.read_scope_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_reader;

RESET ROLE;
