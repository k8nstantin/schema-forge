-- knowledge.sources: one document or file read as evidence (a manual page, a release note, a source file at a release's tag, the upgrade checker's report), with where it is and its content's hash, so a changed page is read again and the old one kept.
CREATE TABLE knowledge.sources (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                                   -- a UUIDv7 made with its row
  kind       TEXT NOT NULL CHECK (kind IN ('manual', 'release_notes', 'source_code', 'upgrade_checker')),                       -- what it is
  locator    TEXT NOT NULL CHECK (length(locator) >= 1),                                                                        -- where: a page's address, or a file's path at a tag (mysql-server@mysql-8.0.46:sql/sys_vars.cc)
  engine_version TEXT REFERENCES cortex.engine_versions (id),                                                                   -- the version it speaks of; NULL for one that speaks of several
  sha256     TEXT NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),                                                                   -- its content's hash as read
  read_by    UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                                                -- the stage run that read it
  read_at    TIMESTAMPTZ NOT NULL DEFAULT now(),                                                                                -- when
  UNIQUE (locator, sha256)
);
