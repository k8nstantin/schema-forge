-- ui.categories: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE ui_owner;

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
    CONSTRAINT categories_rule_check2 CHECK (((rule IS NULL) = (case_sensitive IS NULL))),
    CONSTRAINT categories_colour_check CHECK ((colour ~ '^#[0-9A-Fa-f]{6}$'::text)),
    CONSTRAINT categories_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT categories_made_by_check CHECK ((made_by = ANY (ARRAY['lasso'::text, 'rule'::text]))),
    CONSTRAINT categories_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT categories_position_check CHECK (("position" >= 1)),
    CONSTRAINT categories_rule_check CHECK ((length(rule) >= 1)),
    CONSTRAINT categories_design_id_key UNIQUE (design, id),
    CONSTRAINT categories_design_name_key UNIQUE (design, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT categories_design_position_key UNIQUE (design, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT categories_pkey PRIMARY KEY (id),
    CONSTRAINT categories_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE ui.categories IS 'a category a person makes on the map (screen 11), by a lasso or by a rule on names, with its colour; the map is then drawn by categories, each a column of its own; kept with the design and undone with it';

COMMENT ON COLUMN ui.categories.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN ui.categories.design IS 'the design';

COMMENT ON COLUMN ui.categories.name IS 'its name, as the person gave it (Phone contact pipeline)';

COMMENT ON COLUMN ui.categories.colour IS 'its colour, #rrggbb';

COMMENT ON COLUMN ui.categories.made_by IS 'lasso: objects picked on the map; rule: every object whose name the rule matches';

COMMENT ON COLUMN ui.categories.rule IS 'for a rule, the rule as the person wrote it (name contains InActive); NULL for a lasso';

COMMENT ON COLUMN ui.categories.case_sensitive IS 'for a rule, whether letter case matters; NULL for a lasso';

COMMENT ON COLUMN ui.categories."position" IS 'its place among the design''s categories, left to right on the map';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.categories FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE ui.categories ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON ui.categories TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON ui.categories USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE ui.categories TO cortex_service;
GRANT SELECT ON TABLE ui.categories TO cortex_agent;
GRANT SELECT ON TABLE ui.categories TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO cortex_owner;

RESET ROLE;
