CREATE OR REPLACE PROCEDURE sp_verify_pickup_pin(
    IN  p_tracking_number  VARCHAR,
    IN  p_pin              VARCHAR,
    OUT out_outcome        VARCHAR,
    OUT out_compartment_id VARCHAR
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_compartment_id  VARCHAR;
    v_parcel_status   parcel_status;
    v_pin_id          BIGINT;
    v_pin_hash        VARCHAR;
    v_expires_at      TIMESTAMPTZ;
    v_failed_attempts INT;
BEGIN
    SELECT compartment_id INTO v_compartment_id
    FROM parcels
    WHERE tracking_number = p_tracking_number;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK008',
            MESSAGE = format('Parcel %s does not exist', p_tracking_number);
    END IF;

    IF v_compartment_id IS NOT NULL THEN
        PERFORM 1 FROM compartments WHERE compartment_id = v_compartment_id FOR UPDATE;
    END IF;

    SELECT status, compartment_id INTO v_parcel_status, v_compartment_id
    FROM parcels
    WHERE tracking_number = p_tracking_number
    FOR UPDATE;

    IF v_parcel_status = 'SECURITY_LOCKED' THEN
        INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
        VALUES ('parcel', p_tracking_number, 'ACCESS_DENIED', jsonb_build_object('reason', 'SECURITY_LOCKED'));

        out_outcome := 'SECURITY_LOCKED';
        out_compartment_id := NULL;
        RETURN;
    END IF;

    IF v_parcel_status <> 'STORED_IN_LOCKER' THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK005',
            MESSAGE = format('Parcel %s cannot be picked up while %s', p_tracking_number, v_parcel_status);
    END IF;

    SELECT pin_id, pin_hash, expires_at, failed_attempts
    INTO v_pin_id, v_pin_hash, v_expires_at, v_failed_attempts
    FROM pickup_pins
    WHERE tracking_number = p_tracking_number AND status = 'ACTIVE'
    FOR UPDATE;

    IF NOT FOUND THEN
        out_outcome := 'EXPIRED';
        out_compartment_id := NULL;
        RETURN;
    END IF;

    IF v_expires_at <= now() THEN
        UPDATE pickup_pins
        SET status = 'EXPIRED'
        WHERE pin_id = v_pin_id;

        INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
        VALUES ('parcel', p_tracking_number, 'ACCESS_DENIED', jsonb_build_object('reason', 'PIN_EXPIRED'));

        out_outcome := 'EXPIRED';
        out_compartment_id := NULL;
        RETURN;
    END IF;

    IF fn_matches_pickup_pin(p_pin, v_pin_hash) THEN
        UPDATE pickup_pins
        SET failed_attempts = 0
        WHERE pin_id = v_pin_id;

        UPDATE compartments
        SET is_locked = FALSE
        WHERE compartment_id = v_compartment_id;

        INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
        VALUES ('parcel', p_tracking_number, 'ACCESS_GRANTED', jsonb_build_object('compartment', v_compartment_id));

        out_outcome := 'ACCEPTED';
        out_compartment_id := v_compartment_id;
        RETURN;
    END IF;

    UPDATE pickup_pins
    SET failed_attempts = failed_attempts + 1
    WHERE pin_id = v_pin_id
    RETURNING failed_attempts INTO v_failed_attempts;

    INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
    VALUES ('parcel', p_tracking_number, 'ACCESS_DENIED', jsonb_build_object('failed_attempts', v_failed_attempts));

    IF v_failed_attempts >= 3 THEN
        out_outcome := 'SECURITY_LOCKED';
    ELSE
        out_outcome := 'REJECTED';
    END IF;

    out_compartment_id := NULL;
END;
$$;