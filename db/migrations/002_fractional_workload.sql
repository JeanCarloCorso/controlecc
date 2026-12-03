ALTER TABLE activities
  DROP CONSTRAINT IF EXISTS activities_workload_check,
  ALTER COLUMN workload TYPE numeric(7,2) USING workload::numeric,
  ADD CONSTRAINT activities_workload_check CHECK (workload >= 0 AND workload <= 10000);
