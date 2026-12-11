ALTER TABLE activities
  DROP COLUMN IF EXISTS project_id,
  DROP COLUMN IF EXISTS event_type_id,
  DROP COLUMN IF EXISTS completion_date;

DROP TABLE IF EXISTS projects;
DROP TABLE IF EXISTS event_types;
DROP TABLE IF EXISTS courses;
