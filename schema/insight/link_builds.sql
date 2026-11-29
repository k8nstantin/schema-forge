-- insight.link_builds: when a design's links were last worked out: the turn they are current for, and how many there are; one row per design, rewritten with its links.
CREATE TABLE insight.link_builds (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row
  design    UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  seq       INTEGER NOT NULL CHECK (seq >= 0),                                                               -- the number of the design's newest committed turn when its links were worked out (cortex.turns.seq); 0 before its first
  links     INTEGER NOT NULL CHECK (links >= 0),                                                             -- how many links were written
  built_at  TIMESTAMPTZ NOT NULL DEFAULT now(),                                                              -- when they were written
  UNIQUE (design, id),
  UNIQUE (design)
);
