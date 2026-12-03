--
-- Name: turns; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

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
    CONSTRAINT turns_check1 CHECK (((seq IS NULL) = (state = ANY (ARRAY['open'::text, 'rejected'::text])))),
    CONSTRAINT turns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT turns_kind_check CHECK ((kind = ANY (ARRAY['import'::text, 'edit'::text, 'agent'::text, 'undo'::text, 'restore'::text, 'switch'::text]))),
    CONSTRAINT turns_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT turns_open_has_lease CHECK (((state <> 'open'::text) OR (lease_until IS NOT NULL))),
    CONSTRAINT turns_seq_check CHECK ((seq >= 1)),
    CONSTRAINT turns_state_check CHECK ((state = ANY (ARRAY['open'::text, 'committed'::text, 'rejected'::text, 'undone'::text])))
);


ALTER TABLE cortex.turns OWNER TO cortex_owner;

--
-- Name: TABLE turns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.turns IS 'one round of work on a design (an import, a person''s edit, the agent''s answer to a prompt, an undo, a restore); every change belongs to one; a named turn is a savepoint.';

--
-- Name: COLUMN turns.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.id IS 'a UUIDv7 made with its row: turns sort in the order they began';

--
-- Name: COLUMN turns.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.design IS 'the design';

--
-- Name: COLUMN turns.branch; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.branch IS 'the branch it was made on';

--
-- Name: COLUMN turns.parent; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.parent IS 'the turn it follows: the branch''s head when it began; NULL for a design''s first';

--
-- Name: COLUMN turns.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.kind IS 'what made it';

--
-- Name: COLUMN turns.state; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.state IS 'open while it runs; committed or rejected when it ends; undone when a later turn undid it';

--
-- Name: COLUMN turns.seq; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.seq IS 'its place in its design''s commit order, given when it commits; NULL until then';

--
-- Name: COLUMN turns.author; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.author IS 'who made it: a person''s name, or the agent''s';

--
-- Name: COLUMN turns.prompt; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.prompt IS 'the prompt it answers, for an agent''s turn';

--
-- Name: COLUMN turns.summary; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.summary IS 'what it did, in a sentence';

--
-- Name: COLUMN turns.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.name IS 'its savepoint name, when someone named it; NULL otherwise';

--
-- Name: COLUMN turns.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.started_at IS 'when it began';

--
-- Name: COLUMN turns.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.ended_at IS 'when it ended; NULL while open';

--
-- Name: COLUMN turns.lease_until; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.lease_until IS 'while open, until when its holder holds it: set when it opens and pushed forward by its holder, by the database''s clock; past it the turn is stale and the next opener ends it (decision turn-lease)';

--
-- Data for Name: turns; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.turns (id, design, branch, parent, kind, state, seq, author, prompt, summary, name, started_at, ended_at, lease_until) FROM stdin;
\.

--
-- Name: turns turns_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_id_key UNIQUE (design, id);

--
-- Name: turns turns_design_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_name_key UNIQUE (design, name);

--
-- Name: turns turns_design_seq_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_seq_key UNIQUE (design, seq);

--
-- Name: turns turns_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_pkey PRIMARY KEY (id);

--
-- Name: turns_branch; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX turns_branch ON cortex.turns USING btree (design, branch);

--
-- Name: turns_one_open; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX turns_one_open ON cortex.turns USING btree (design) WHERE (state = 'open'::text);

--
-- Name: turns_parent; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX turns_parent ON cortex.turns USING btree (design, parent);

--
-- Name: turns notify_turn; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER notify_turn BEFORE UPDATE OF state ON cortex.turns FOR EACH ROW EXECUTE FUNCTION cortex.notify_turn();

--
-- Name: turns turns_design_branch_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_branch_fkey FOREIGN KEY (design, branch) REFERENCES cortex.branches(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: turns turns_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: turns turns_design_parent_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: turns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.turns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: turns own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.turns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: turns; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.turns ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE turns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_service;
GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_agent;
GRANT SELECT ON TABLE cortex.turns TO cortex_reader;

