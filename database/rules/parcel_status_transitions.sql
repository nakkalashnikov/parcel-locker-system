INSERT INTO parcel_status_transitions (from_status, to_status) VALUES
('CREATED', 'ASSIGNED_TO_COURIER'),
('ASSIGNED_TO_COURIER', 'IN_TRANSIT'),
('IN_TRANSIT', 'STORED_IN_LOCKER'),
('STORED_IN_LOCKER', 'DELIVERED'),
('STORED_IN_LOCKER', 'SECURITY_LOCKED'),
('STORED_IN_LOCKER', 'EXPIRED_RETURN_PENDING'),
('SECURITY_LOCKED', 'STORED_IN_LOCKER'),
('SECURITY_LOCKED', 'EXPIRED_RETURN_PENDING'),
('EXPIRED_RETURN_PENDING', 'RETURNED')
ON CONFLICT (from_status, to_status) DO NOTHING;

CREATE OR REPLACE FUNCTION fn_reject_illegal_parcel_transition()
RETURNS TRIGGER AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM parcel_status_transitions
        WHERE from_status = OLD.status AND to_status = NEW.status
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK005',
            MESSAGE = format('Parcel %s cannot move from %s to %s', OLD.tracking_number, OLD.status, NEW.status);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_parcels_check_status_transition ON parcels;
CREATE TRIGGER trg_parcels_check_status_transition
    BEFORE UPDATE OF status ON parcels
    FOR EACH ROW
    WHEN (OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION fn_reject_illegal_parcel_transition();
