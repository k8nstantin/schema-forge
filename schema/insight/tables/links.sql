-- insight.links: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.links (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    verb text NOT NULL,
    target uuid,
    target_namespace text,
    target_name text,
    pattern text,
    source text NOT NULL,
    line integer,
    statement text,
    "position" integer NOT NULL,
    CONSTRAINT links_check CHECK (((target IS NOT NULL) OR (target_name IS NOT NULL) OR (pattern IS NOT NULL))),
    CONSTRAINT links_source_check2 CHECK (((source = 'body'::text) = ((line IS NOT NULL) AND (statement IS NOT NULL)))),
    CONSTRAINT links_target_name_check2 CHECK (((target_name IS NULL) OR (pattern IS NULL))),
    CONSTRAINT links_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT links_line_check CHECK ((line >= 1)),
    CONSTRAINT links_pattern_check CHECK ((length(pattern) >= 1)),
    CONSTRAINT links_position_check CHECK (("position" >= 1)),
    CONSTRAINT links_source_check CHECK ((source = ANY (ARRAY['body'::text, 'model'::text]))),
    CONSTRAINT links_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT links_target_name_check CHECK ((length(target_name) >= 1)),
    CONSTRAINT links_target_namespace_check CHECK ((length(target_namespace) >= 1)),
    CONSTRAINT links_verb_check CHECK ((verb = ANY (ARRAY['calls'::text, 'reads'::text, 'writes'::text, 'creates'::text, 'alters'::text, 'drops'::text, 'on'::text, 'references'::text, 'uses'::text]))),
    CONSTRAINT links_design_id_key UNIQUE (design, id),
    CONSTRAINT links_design_object_position_key UNIQUE (design, object, "position"),
    CONSTRAINT links_pkey PRIMARY KEY (id),
    CONSTRAINT links_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT links_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT links_design_target_fkey FOREIGN KEY (design, target) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (target) DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.links IS 'one fact an object states about another (what calls, reads, writes, makes, changes or drops what), read from its body with the line and the statement as evidence, or taken from the model; worked out again whenever a turn changes the design, never typed and never logged.';

COMMENT ON COLUMN insight.links.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.links.design IS 'the design';

COMMENT ON COLUMN insight.links.object IS 'the object that states it (a procedure, a trigger, a view, a table with a foreign key)';

COMMENT ON COLUMN insight.links.verb IS 'what it does to the other: calls a routine; reads, writes, creates, alters or drops a table; is on its table (a trigger); references it by a foreign key; uses it as the engine declares (a library, a MERGE table''s tables)';

COMMENT ON COLUMN insight.links.target IS 'the object it names, when the name resolves in the design; NULL when it does not, or when that object has gone since the links were worked out';

COMMENT ON COLUMN insight.links.target_namespace IS 'the namespace of the name as the body gives it or implies it; NULL when the name says none and none is implied';

COMMENT ON COLUMN insight.links.target_name IS 'the name as written, unquoted; NULL for a name built while it runs';

COMMENT ON COLUMN insight.links.pattern IS 'for a name built while it runs, a LIKE pattern of its fixed parts (log\_%): every table it can reach; NULL otherwise';

COMMENT ON COLUMN insight.links.source IS 'body: read from the object''s definition; model: a dependency the engine declares, a foreign key or a trigger''s table';

COMMENT ON COLUMN insight.links.line IS 'for a fact read from a body, the line of the body it is on; NULL for the model''s';

COMMENT ON COLUMN insight.links.statement IS 'for a fact read from a body, the statement it is in, as written; NULL for the model''s';

COMMENT ON COLUMN insight.links."position" IS 'its place among its object''s links, in the order they were read';

CREATE INDEX links_target ON insight.links USING btree (design, target);

ALTER TABLE insight.links ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.links TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.links USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.links TO cortex_service;
GRANT SELECT ON TABLE insight.links TO cortex_agent;
GRANT SELECT ON TABLE insight.links TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.links TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.links TO cortex_owner;

RESET ROLE;
