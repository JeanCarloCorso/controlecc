ALTER TABLE activities
  DROP CONSTRAINT IF EXISTS activities_workload_check,
  ADD CONSTRAINT activities_workload_check CHECK (workload >= 0 AND workload <= 10000);
