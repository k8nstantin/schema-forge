-- knowledge.rule_trait_conditions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.rule_trait_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    trait uuid NOT NULL,
    test text NOT NULL,
    value text,
    CONSTRAINT rule_trait_conditions_check CHECK (((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'starts_with'::text, 'contains_item'::text, 'matches'::text])) = (value IS NOT NULL))),
    CONSTRAINT rule_trait_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_trait_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_trait_conditions_test_check CHECK ((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'starts_with'::text, 'contains_item'::text, 'matches'::text, 'is_null'::text, 'not_null'::text, 'any'::text]))),
    CONSTRAINT rule_trait_conditions_pkey PRIMARY KEY (id),
    CONSTRAINT rule_trait_conditions_rule_grp_trait_test_value_key UNIQUE (rule, grp, trait, test, value),
    CONSTRAINT rule_trait_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE,
    CONSTRAINT rule_trait_conditions_trait_fkey FOREIGN KEY (trait) REFERENCES knowledge.traits(id)
);

COMMENT ON TABLE knowledge.rule_trait_conditions IS 'a rule''s condition on a design''s object: a registered trait (a column of its design tables) compared with a value; conditions of one group all hold, and any group holding fires the rule.';

COMMENT ON COLUMN knowledge.rule_trait_conditions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.rule_trait_conditions.rule IS 'the rule';

COMMENT ON COLUMN knowledge.rule_trait_conditions.grp IS 'its group within the rule';

COMMENT ON COLUMN knowledge.rule_trait_conditions.trait IS 'the trait tested';

COMMENT ON COLUMN knowledge.rule_trait_conditions.test IS 'how it is compared; contains_item: the value is one item of a comma-separated list (a flag of sql_mode); matches: the value, a POSIX regular expression, matches it (a body naming PASSWORD()); any: every object of the trait''s kind';

COMMENT ON COLUMN knowledge.rule_trait_conditions.value IS 'the value compared with; NULL for is_null, not_null and any';

CREATE INDEX rule_trait_conditions_trait ON knowledge.rule_trait_conditions USING btree (trait);

GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_trait_conditions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_trait_conditions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_trait_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
