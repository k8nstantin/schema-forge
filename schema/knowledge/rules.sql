-- knowledge.rules: one rule of an engine, as a row, never code: the dimension it belongs to, the move it judges (an upgrade, a setting changed, an account dropped, an object renamed), its verdict on what it catches, hard or soft, its sentence and how it is known; its conditions, evidence and crossings are rows of their own.
CREATE TABLE knowledge.rules (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                              -- a UUIDv7 made with its row
  engine     TEXT NOT NULL REFERENCES cortex.engines (id) ON DELETE CASCADE,                                               -- the engine whose designs it judges
  key        TEXT NOT NULL CHECK (key ~ '^[a-z][a-z0-9_.]*$'),                                                             -- as tools and screens name it (scheduling.events_stop)
  dimension  UUID NOT NULL REFERENCES knowledge.dimensions (id),                                                           -- the dimension (a tooth) it belongs to
  move       TEXT NOT NULL CHECK (move IN ('upgrade', 'downgrade', 'set', 'lock', 'drop_account', 'grant', 'revoke',
                                           'add', 'remove', 'modify', 'rename', 'move_server')),                           -- the move it judges
  verdict    TEXT NOT NULL CHECK (verdict IN ('breaks', 'changes', 'clear', 'working')),                                   -- what it says of each object it catches: breaks, changes, clear, or still being worked out
  reach      TEXT NOT NULL CHECK (reach IN ('hard', 'soft')),                                                              -- hard: across versions of one engine; soft: across flavors or engines
  sentence   TEXT NOT NULL CHECK (length(sentence) >= 1),                                                                  -- what it says, as the screens show it (with the Event Scheduler off, no scheduled event runs)
  state      TEXT NOT NULL CHECK (state IN ('proposed', 'documented', 'proven', 'retired')),                               -- proposed by the refresher's inference and not yet accepted; documented: accepted, resting on passages; proven: resting on probe runs; retired: no longer applied
  proposed_by UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                                          -- the stage run that proposed or recorded it
  accepted_by TEXT CHECK (length(accepted_by) >= 1),                                                                       -- who accepted it; NULL while proposed
  UNIQUE (engine, key),
  CHECK ((state = 'proposed') = (accepted_by IS NULL))
);
