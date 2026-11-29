-- ui.object_places: an object put in a subject area of its own namespace by hand, over the family its name gives it. One row at most per object, its id the object's; a row exists only when a person placed it.
CREATE TABLE ui.object_places (
  id            UUID NOT NULL PRIMARY KEY,                                                                     -- the object
  design        UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,  -- the design
  namespace     UUID NOT NULL,                                                                                 -- the namespace of both the object and the area: an area holds only its own namespace's objects
  subject_area  UUID NOT NULL,                                                                                 -- the area it is put in
  UNIQUE (design, id),
  FOREIGN KEY (design, id) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, id, namespace) REFERENCES cortex.objects (design, id, namespace) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, subject_area, namespace) REFERENCES ui.subject_areas (design, id, namespace) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX object_places_subject_area ON ui.object_places (design, subject_area);
