-- cortex.read_scope_objects: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.read_scope_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text,
    namespace text,
    name text,
    pattern text,
    CONSTRAINT read_scope_objects_check CHECK ((num_nonnulls(name, pattern) = 1)),
    CONSTRAINT read_scope_objects_kind_check CHECK (((kind IS NOT NULL) = (name IS NOT NULL))),
    CONSTRAINT read_scope_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scope_objects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT read_scope_objects_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT read_scope_objects_pattern_check CHECK ((length(pattern) >= 1)),
    CONSTRAINT read_scope_objects_pkey PRIMARY KEY (id),
    CONSTRAINT read_scope_objects_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id),
    CONSTRAINT read_scope_objects_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.read_scope_objects IS 'the objects a choice reads, each by its name or a pattern; none: every object; a whole database is its namespace with the pattern %';

COMMENT ON COLUMN cortex.read_scope_objects.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.read_scope_objects.scope IS 'the choice';

COMMENT ON COLUMN cortex.read_scope_objects.kind IS 'the kind of the object named, since a table and a procedure may share a name (mysql/table); NULL with a pattern, which matches every kind chosen';

COMMENT ON COLUMN cortex.read_scope_objects.namespace IS 'the database that holds it; NULL for an object of the server itself, which no database holds (an account, a role, a tablespace)';

COMMENT ON COLUMN cortex.read_scope_objects.name IS 'the object''s name, as the server holds it; exactly one of name and pattern';

COMMENT ON COLUMN cortex.read_scope_objects.pattern IS 'a LIKE pattern of names; exactly one of name and pattern';

CREATE INDEX read_scope_objects_kind ON cortex.read_scope_objects USING btree (kind);

CREATE INDEX read_scope_objects_scope ON cortex.read_scope_objects USING btree (scope);

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_objects DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();

GRANT SELECT,INSERT ON TABLE cortex.read_scope_objects TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_reader;

RESET ROLE;
