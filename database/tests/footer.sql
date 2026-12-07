SELECT case_name, detail FROM check_results WHERE NOT passed;
SELECT count(*) FILTER (WHERE passed) AS passed, count(*) FILTER (WHERE NOT passed) AS failed FROM check_results;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM check_results WHERE NOT passed) OR NOT EXISTS (SELECT 1 FROM check_results) THEN
        RAISE EXCEPTION 'database tests failed';
    END IF;
END
$$;

ROLLBACK;
