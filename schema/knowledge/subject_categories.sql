-- knowledge.subject_categories: what a subject governs, our grouping and not the engine's (a system variable under replication, InnoDB, security), declared by each engine and written by the refresher, so a screen groups any engine's subjects without naming them.
CREATE TABLE knowledge.subject_categories (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  subject     UUID NOT NULL UNIQUE REFERENCES knowledge.subjects (id),                             -- the subject (the system variable innodb_buffer_pool_size)
  category    TEXT NOT NULL CHECK (length(category) >= 1),                                         -- what it governs, as the screens name it (InnoDB)
  written_by  UUID NOT NULL REFERENCES knowledge.stage_runs (id)                                    -- the refresher's stage run that wrote it, from the engine's declaration
);
