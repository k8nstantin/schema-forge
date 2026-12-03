--
-- Name: categories; Type: TABLE; Schema: ui; Owner: ui_owner
--

CREATE TABLE ui.categories (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    name text NOT NULL,
    colour text NOT NULL,
    made_by text NOT NULL,
    rule text,
    case_sensitive boolean,
    "position" integer NOT NULL,
    CONSTRAINT categories_check CHECK (((made_by = 'rule'::text) = (rule IS NOT NULL))),
    CONSTRAINT categories_check1 CHECK (((rule IS NULL) = (case_sensitive IS NULL))),
    CONSTRAINT categories_colour_check CHECK ((colour ~ '^#[0-9A-Fa-f]{6}$'::text)),
    CONSTRAINT categories_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT categories_made_by_check CHECK ((made_by = ANY (ARRAY['lasso'::text, 'rule'::text]))),
    CONSTRAINT categories_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT categories_position_check CHECK (("position" >= 1)),
    CONSTRAINT categories_rule_check CHECK ((length(rule) >= 1))
);


ALTER TABLE ui.categories OWNER TO ui_owner;

--
-- Name: TABLE categories; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON TABLE ui.categories IS 'a category a person makes on the map (screen 11), by a lasso or by a rule on names, with its colour; the map is then drawn by categories, each a column of its own; kept with the design and undone with it';

--
-- Name: COLUMN categories.id; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN categories.design; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.design IS 'the design';

--
-- Name: COLUMN categories.name; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.name IS 'its name, as the person gave it (Phone contact pipeline)';

--
-- Name: COLUMN categories.colour; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.colour IS 'its colour, #rrggbb';

--
-- Name: COLUMN categories.made_by; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.made_by IS 'lasso: objects picked on the map; rule: every object whose name the rule matches';

--
-- Name: COLUMN categories.rule; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.rule IS 'for a rule, the rule as the person wrote it (name contains InActive); NULL for a lasso';

--
-- Name: COLUMN categories.case_sensitive; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.case_sensitive IS 'for a rule, whether letter case matters; NULL for a lasso';

--
-- Name: COLUMN categories."position"; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories."position" IS 'its place among the design''s categories, left to right on the map';

--
-- Data for Name: categories; Type: TABLE DATA; Schema: ui; Owner: ui_owner
--

COPY ui.categories (id, design, name, colour, made_by, rule, case_sensitive, "position") FROM stdin;
\.

--
-- Name: categories categories_design_id_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_id_key UNIQUE (design, id);

--
-- Name: categories categories_design_name_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_name_key UNIQUE (design, name) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: categories categories_design_position_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_position_key UNIQUE (design, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (id);

--
-- Name: categories log_row; Type: TRIGGER; Schema: ui; Owner: ui_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.categories FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: categories categories_design_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: categories; Type: ROW SECURITY; Schema: ui; Owner: ui_owner
--

ALTER TABLE ui.categories ENABLE ROW LEVEL SECURITY;

--
-- Name: categories everyone; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY everyone ON ui.categories TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: categories own_engine; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY own_engine ON ui.categories USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE categories; Type: ACL; Schema: ui; Owner: ui_owner
--

GRANT SELECT ON TABLE ui.categories TO cortex_service;
GRANT SELECT ON TABLE ui.categories TO cortex_agent;
GRANT SELECT ON TABLE ui.categories TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO cortex_owner;

