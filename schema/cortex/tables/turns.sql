-- cortex.turns: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.turns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    branch uuid NOT NULL,
    parent uuid,
    kind text NOT NULL,
    state text DEFAULT 'open'::text NOT NULL,
    seq integer,
    author text NOT NULL,
    prompt text,
    summary text,
    name text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    lease_until timestamp with time zone DEFAULT (now() + '00:00:30'::interval),
    CONSTRAINT turns_author_check CHECK ((length(author) >= 1)),
    CONSTRAINT turns_check CHECK (((state = 'open'::text) = (ended_at IS NULL))),
    CONSTRAINT turns_seq_check2 CHECK (((seq IS NULL) = (state = ANY (ARRAY['open'::text, 'rejected'::text])))),
    CONSTRAINT turns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT turns_kind_check CHECK ((kind = ANY (ARRAY['import'::text, 'edit'::text, 'agent'::text, 'undo'::text, 'restore'::text, 'switch'::text]))),
    CONSTRAINT turns_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT turns_open_has_lease_check CHECK (((state <> 'open'::text) OR (lease_until IS NOT NULL))),
    CONSTRAINT turns_seq_check CHECK ((seq >= 1)),
    CONSTRAINT turns_state_check CHECK ((state = ANY (ARRAY['open'::text, 'committed'::text, 'rejected'::text, 'undone'::text]))),
    CONSTRAINT turns_design_id_key UNIQUE (design, id),
    CONSTRAINT turns_design_name_key UNIQUE (design, name),
    CONSTRAINT turns_design_seq_key UNIQUE (design, seq),
    CONSTRAINT turns_pkey PRIMARY KEY (id),
    CONSTRAINT turns_design_branch_fkey FOREIGN KEY (design, branch) REFERENCES cortex.branches(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT turns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT turns_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.turns IS 'one round of work on a design (an import, a person''s edit, the agent''s answer to a prompt, an undo, a restore); every change belongs to one; a named turn is a savepoint.';

COMMENT ON COLUMN cortex.turns.id IS 'a UUIDv7 made with its row: turns sort in the order they began';

COMMENT ON COLUMN cortex.turns.design IS 'the design';

COMMENT ON COLUMN cortex.turns.branch IS 'the branch it was made on';

COMMENT ON COLUMN cortex.turns.parent IS 'the turn it follows: the branch''s head when it began; NULL for a design''s first';

COMMENT ON COLUMN cortex.turns.kind IS 'what made it';

COMMENT ON COLUMN cortex.turns.state IS 'open while it runs; committed or rejected when it ends; undone when a later turn undid it';

COMMENT ON COLUMN cortex.turns.seq IS 'its place in its design''s commit order, given when it commits; NULL until then';

COMMENT ON COLUMN cortex.turns.author IS 'who made it: a person''s name, or the agent''s';

COMMENT ON COLUMN cortex.turns.prompt IS 'the prompt it answers, for an agent''s turn';

COMMENT ON COLUMN cortex.turns.summary IS 'what it did, in a sentence';

COMMENT ON COLUMN cortex.turns.name IS 'its savepoint name, when someone named it; NULL otherwise';

COMMENT ON COLUMN cortex.turns.started_at IS 'when it began';

COMMENT ON COLUMN cortex.turns.ended_at IS 'when it ended; NULL while open';

COMMENT ON COLUMN cortex.turns.lease_until IS 'while open, until when its holder holds it: set when it opens and pushed forward by its holder, by the database''s clock; past it the turn is stale and the next opener ends it (decision turn-lease)';

CREATE INDEX turns_branch ON cortex.turns USING btree (design, branch);

CREATE UNIQUE INDEX turns_one_open ON cortex.turns USING btree (design) WHERE (state = 'open'::text);

CREATE INDEX turns_parent ON cortex.turns USING btree (design, parent);

CREATE TRIGGER notify_turn BEFORE UPDATE OF state ON cortex.turns FOR EACH ROW EXECUTE FUNCTION cortex.notify_turn();

ALTER TABLE cortex.turns ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.turns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.turns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_service;
GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_agent;
GRANT SELECT ON TABLE cortex.turns TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.turns TO sonar_owner;

RESET ROLE;
