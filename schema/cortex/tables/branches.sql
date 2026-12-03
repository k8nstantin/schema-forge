-- cortex.branches: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.branches (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT branches_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT branches_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT branches_design_id_key UNIQUE (design, id),
    CONSTRAINT branches_design_name_key UNIQUE (design, name),
    CONSTRAINT branches_pkey PRIMARY KEY (id),
    CONSTRAINT branches_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.branches IS 'the lines of work of a design; a design has its first, main, from when it is made, and its head is its newest committed turn.';

COMMENT ON COLUMN cortex.branches.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.branches.design IS 'the design';

COMMENT ON COLUMN cortex.branches.name IS 'as people call it (main)';

COMMENT ON COLUMN cortex.branches.created_at IS 'when it was made';

ALTER TABLE cortex.branches ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.branches TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.branches USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.branches TO cortex_service;
GRANT SELECT ON TABLE cortex.branches TO cortex_agent;
GRANT SELECT ON TABLE cortex.branches TO cortex_reader;

RESET ROLE;
