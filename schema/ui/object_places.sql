-- ui.object_places: an object put in a subject area by hand, over the family its name gives it. One row at most per object, its id the object's; a row exists only when a person placed it.
CREATE TABLE ui.object_places (
  id            UUID NOT NULL PRIMARY KEY,                                                                     -- the object
  design        UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,  -- the design
  subject_area  UUID NOT NULL,                                                                                 -- the area it is put in
  UNIQUE (design, id),
  FOREIGN KEY (design, id) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, subject_area) REFERENCES ui.subject_areas (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX object_places_subject_area ON ui.object_places (design, subject_area);
