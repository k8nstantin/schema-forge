--
-- Name: dependencies; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.dependencies (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    uses uuid,
    "as" text NOT NULL,
    "position" integer DEFAULT 1 NOT NULL,
    uses_namespace text,
    uses_name text,
    uses_kind text,
    CONSTRAINT dependencies_as_check CHECK (("as" ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT dependencies_check CHECK ((object <> uses)),
    CONSTRAINT dependencies_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dependencies_position_check CHECK (("position" >= 1)),
    CONSTRAINT dependencies_target CHECK (((num_nonnulls(uses, uses_name) = 1) AND ((uses_namespace IS NULL) OR (uses_name IS NOT NULL)) AND ((uses_kind IS NULL) = (uses_name IS NULL)))),
    CONSTRAINT dependencies_uses_name_check CHECK ((length(uses_name) >= 1)),
    CONSTRAINT dependencies_uses_namespace_check CHECK ((length(uses_namespace) >= 1))
);


ALTER TABLE cortex.dependencies OWNER TO cortex_owner;

--
-- Name: TABLE dependencies; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.dependencies IS 'what an object uses, and as what (a view''s tables, a trigger''s function, a routine''s tables where the engine says): what the canvas draws as lineage and the agent follows as impact; a used object cannot go while what uses it stays.';

--
-- Name: COLUMN dependencies.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN dependencies.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.design IS 'the design';

--
-- Name: COLUMN dependencies.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.object IS 'the object that uses';

--
-- Name: COLUMN dependencies.uses; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses IS 'the object used, in the design; NULL when it is one the design does not hold, named by uses_name';

--
-- Name: COLUMN dependencies."as"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies."as" IS 'the part it plays, as the engine names it (reads, calls, function, type, union)';

--
-- Name: COLUMN dependencies."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies."position" IS 'its place among the object''s dependencies of the same part, where their order means something (a MERGE table''s tables); 1 where it does not';

--
-- Name: COLUMN dependencies.uses_namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_namespace IS 'for an object used that is not in the design, the namespace that holds it; NULL for one of the server itself and otherwise';

--
-- Name: COLUMN dependencies.uses_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_name IS 'for an object used that is not in the design, its name, as the server holds it; NULL otherwise';

--
-- Name: COLUMN dependencies.uses_kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_kind IS 'for an object used that is not in the design, its kind (mysql/table); NULL otherwise';

--
-- Data for Name: dependencies; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.dependencies (id, design, object, uses, "as", "position", uses_namespace, uses_name, uses_kind) FROM stdin;
\.

--
-- Name: dependencies dependencies_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_id_key UNIQUE (design, id);

--
-- Name: dependencies dependencies_object_uses_as_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_object_uses_as_key UNIQUE (object, uses, "as") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: dependencies dependencies_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_pkey PRIMARY KEY (id);

--
-- Name: dependencies_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX dependencies_object ON cortex.dependencies USING btree (design, object);

--
-- Name: dependencies_object_uses_name_as; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX dependencies_object_uses_name_as ON cortex.dependencies USING btree (object, uses_namespace, uses_name, uses_kind, "as") NULLS NOT DISTINCT WHERE (uses IS NULL);

--
-- Name: dependencies_uses; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX dependencies_uses ON cortex.dependencies USING btree (design, uses);

--
-- Name: dependencies log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.dependencies FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: dependencies dependencies_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: dependencies dependencies_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: dependencies dependencies_design_uses_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_uses_fkey FOREIGN KEY (design, uses) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;

--
-- Name: dependencies dependencies_uses_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_uses_kind_fkey FOREIGN KEY (uses_kind) REFERENCES cortex.object_kinds(id);

--
-- Name: dependencies; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.dependencies ENABLE ROW LEVEL SECURITY;

--
-- Name: dependencies everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.dependencies TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: dependencies own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.dependencies USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE dependencies; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_agent;
GRANT SELECT ON TABLE cortex.dependencies TO cortex_reader;
GRANT SELECT ON TABLE cortex.dependencies TO insight_service;
GRANT SELECT ON TABLE cortex.dependencies TO knowledge_service;
GRANT SELECT ON TABLE cortex.dependencies TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO engine_mysql_service;

