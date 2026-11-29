CREATE OR REPLACE FUNCTION fn_record_parcel_status_change()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
    VALUES ('parcel', NEW.tracking_number, 'STATUS_CHANGED', jsonb_build_object('from', OLD.status, 'to', NEW.status));
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION fn_record_compartment_state_change()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
    VALUES ('compartment', NEW.compartment_id, 'COMPARTMENT_STATE_CHANGED', jsonb_build_object('from', OLD.state, 'to', NEW.state));
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_parcels_audit_status ON parcels;
CREATE TRIGGER trg_parcels_audit_status
    AFTER UPDATE OF status ON parcels
    FOR EACH ROW
    WHEN (OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION fn_record_parcel_status_change();

DROP TRIGGER IF EXISTS trg_compartments_audit_state ON compartments;
CREATE TRIGGER trg_compartments_audit_state
    AFTER UPDATE OF state ON compartments
    FOR EACH ROW
    WHEN (OLD.state IS DISTINCT FROM NEW.state)
    EXECUTE FUNCTION fn_record_compartment_state_change();
