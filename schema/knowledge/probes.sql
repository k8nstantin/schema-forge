-- knowledge.probes: one test the refresher runs on every build, kept as data: its statements, the subject it tests, and what each outcome means, so a fact a catalog cannot state is proven on the server itself.
CREATE TABLE knowledge.probes (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),   -- a UUIDv7 made with its row
  key            TEXT NOT NULL UNIQUE CHECK (key ~ '^[a-z][a-z0-9_.]*$'),                           -- as tools name it (variable.set_global, keyword.reserved)
  kind           UUID NOT NULL REFERENCES knowledge.subject_kinds (id),                             -- the kind of subject it tests
  aspect         TEXT NOT NULL CHECK (aspect ~ '^[a-z][a-z0-9_]*$'),                                -- what of the subject it tests (settable_global, reserved)
  statements     TEXT NOT NULL CHECK (length(statements) >= 1),                                     -- the statements it sends, {subject} standing for the subject's name (SET GLOBAL {subject} = @@GLOBAL.{subject};)
  accepted_means TEXT NOT NULL CHECK (length(accepted_means) >= 1),                                 -- what it proves when the server accepts it
  refused_means  TEXT NOT NULL CHECK (length(refused_means) >= 1),                                  -- what it proves when the server refuses it
  UNIQUE (kind, aspect)
);
