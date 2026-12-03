-- knowledge.passages: one passage of a source, its text exactly as read, with its hash and, where vectors are on, its embedding (decision knowledge-vectors); a passage documents a fact, it never proves one.
CREATE TABLE knowledge.passages (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  source      UUID NOT NULL REFERENCES knowledge.sources (id),                                     -- the source it is part of
  position    INTEGER NOT NULL CHECK (position >= 1),                                              -- its place in the source
  text        TEXT NOT NULL CHECK (length(text) >= 1),                                             -- its text, exactly as read
  sha256      TEXT NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),                                     -- its text's hash
  embedding   REAL[] CHECK (embedding IS NULL OR cardinality(embedding) >= 1),                     -- its embedding where vectors are on, as an array of reals (cast to pgvector's type where the extension is present); NULL until made
  embedded_by TEXT CHECK (length(embedded_by) >= 1),                                               -- the embedding model that made it; NULL with no embedding
  UNIQUE (source, position),
  CHECK ((embedding IS NULL) = (embedded_by IS NULL))
);
