-- knowledge.rule_move_conditions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.rule_move_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    parameter text NOT NULL,
    test text NOT NULL,
    value text NOT NULL,
    CONSTRAINT rule_move_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_move_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_move_conditions_parameter_check CHECK ((parameter ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT rule_move_conditions_test_check CHECK ((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'in'::text, 'not_in'::text]))),
    CONSTRAINT rule_move_conditions_value_check CHECK ((length(value) >= 1)),
    CONSTRAINT rule_move_conditions_pkey PRIMARY KEY (id),
    CONSTRAINT rule_move_conditions_rule_grp_parameter_test_value_key UNIQUE (rule, grp, parameter, test, value),
    CONSTRAINT rule_move_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE
);

COMMENT ON TABLE knowledge.rule_move_conditions IS 'a rule''s condition on the move itself (the value a setting goes to, the method of an upgrade, the account dropped); conditions of one group all hold, and any group holding fires the rule.';

COMMENT ON COLUMN knowledge.rule_move_conditions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.rule_move_conditions.rule IS 'the rule';

COMMENT ON COLUMN knowledge.rule_move_conditions.grp IS 'its group within the rule';

COMMENT ON COLUMN knowledge.rule_move_conditions.parameter IS 'the move''s parameter (to_value, method, account)';

COMMENT ON COLUMN knowledge.rule_move_conditions.test IS 'how it is compared';

COMMENT ON COLUMN knowledge.rule_move_conditions.value IS 'the value; for in and not_in, values separated by commas (OFF,DISABLED)';

GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_move_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
