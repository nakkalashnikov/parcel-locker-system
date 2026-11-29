CREATE OR REPLACE FUNCTION fn_reject_audit_log_change()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION USING
        ERRCODE = 'LK009',
        MESSAGE = format('The audit log is append-only, %s is forbidden', TG_OP);
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_audit_event_log_append_only ON audit_event_log;
CREATE TRIGGER trg_audit_event_log_append_only
    BEFORE UPDATE OR DELETE OR TRUNCATE ON audit_event_log
    FOR EACH STATEMENT EXECUTE FUNCTION fn_reject_audit_log_change();
