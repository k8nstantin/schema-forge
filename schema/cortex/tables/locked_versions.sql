-- cortex.locked_versions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.locked_versions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    number integer NOT NULL,
    hash text NOT NULL,
    locked_by text NOT NULL,
    locked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT locked_versions_hash_check CHECK ((hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT locked_versions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT locked_versions_locked_by_check CHECK ((length(locked_by) >= 1)),
    CONSTRAINT locked_versions_number_check CHECK ((number >= 1)),
    CONSTRAINT locked_versions_design_id_key UNIQUE (design, id),
    CONSTRAINT locked_versions_design_number_key UNIQUE (design, number),
    CONSTRAINT locked_versions_pkey PRIMARY KEY (id),
    CONSTRAINT locked_versions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT locked_versions_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.locked_versions IS 'a locked version of a design: the log up to one committed turn, its number and the hash of the model it gives; locked once, never changed.';

COMMENT ON COLUMN cortex.locked_versions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.locked_versions.design IS 'the design';

COMMENT ON COLUMN cortex.locked_versions.turn IS 'the last turn it holds';

COMMENT ON COLUMN cortex.locked_versions.number IS 'its number in the design: 1, 2, 3';

COMMENT ON COLUMN cortex.locked_versions.hash IS 'the SHA-256 of the model at that turn';

COMMENT ON COLUMN cortex.locked_versions.locked_by IS 'who locked it';

COMMENT ON COLUMN cortex.locked_versions.locked_at IS 'when';

CREATE INDEX locked_versions_turn ON cortex.locked_versions USING btree (design, turn);

ALTER TABLE cortex.locked_versions ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.locked_versions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.locked_versions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.locked_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_reader;

RESET ROLE;
