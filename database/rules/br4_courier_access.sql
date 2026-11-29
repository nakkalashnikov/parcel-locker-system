CREATE OR REPLACE FUNCTION fn_require_courier_access(
    p_tracking_number VARCHAR,
    p_courier_id      UUID,
    p_purpose         assignment_purpose
)
RETURNS VOID AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM courier_assignments
        WHERE tracking_number = p_tracking_number
          AND courier_id = p_courier_id
          AND purpose = p_purpose
          AND status = 'ACTIVE'
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK003',
            MESSAGE = format('Courier %s has no active %s assignment for parcel %s', p_courier_id, p_purpose, p_tracking_number);
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM couriers
        WHERE courier_id = p_courier_id AND shift_status = 'ON_DUTY'
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK004',
            MESSAGE = format('Courier %s is not on duty', p_courier_id);
    END IF;
END;
$$ LANGUAGE plpgsql STABLE;
