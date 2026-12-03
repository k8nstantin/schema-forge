-- ui.category_members: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE ui_owner;

CREATE TABLE ui.category_members (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    category uuid NOT NULL,
    object uuid NOT NULL,
    CONSTRAINT category_members_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT category_members_design_id_key UNIQUE (design, id),
    CONSTRAINT category_members_design_object_key UNIQUE (design, object) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT category_members_pkey PRIMARY KEY (id),
    CONSTRAINT category_members_design_category_fkey FOREIGN KEY (design, category) REFERENCES ui.categories(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT category_members_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT category_members_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE ui.category_members IS 'an object in a category; an object is in one category at most, and goes from it when it goes from the design';

COMMENT ON COLUMN ui.category_members.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN ui.category_members.design IS 'the design';

COMMENT ON COLUMN ui.category_members.category IS 'the category';

COMMENT ON COLUMN ui.category_members.object IS 'the object';

CREATE INDEX category_members_category ON ui.category_members USING btree (design, category);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.category_members FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE ui.category_members ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON ui.category_members TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON ui.category_members USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE ui.category_members TO cortex_service;
GRANT SELECT ON TABLE ui.category_members TO cortex_agent;
GRANT SELECT ON TABLE ui.category_members TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO cortex_owner;

RESET ROLE;
