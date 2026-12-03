-- knowledge.subjects: one thing facts are about (the system variable event_scheduler, the privilege SET_ANY_DEFINER), named as the engine names it, unique within its kind; made by the refresher the first time a harvest, a probe or a source meets it.
CREATE TABLE knowledge.subjects (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  kind      UUID NOT NULL REFERENCES knowledge.subject_kinds (id),                               -- its kind
  name      TEXT NOT NULL CHECK (length(name) >= 1),                                             -- as the engine names it, exactly (event_scheduler)
  first_seen UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                 -- the stage run that first met it
  UNIQUE (kind, name)
);
