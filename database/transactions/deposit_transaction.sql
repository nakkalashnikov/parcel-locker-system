CREATE OR REPLACE PROCEDURE sp_deposit_parcel(
    IN  p_tracking_number       VARCHAR,
    IN  p_compartment_id        VARCHAR,
    IN  p_courier_id            UUID,
    IN  p_door_closed_confirmed BOOLEAN,
    OUT out_pin_expiry          TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_parcel_status parcel_status;
BEGIN
    PERFORM 1 FROM compartments WHERE compartment_id = p_compartment_id FOR UPDATE;

    SELECT status INTO v_parcel_status
    FROM parcels
    WHERE tracking_number = p_tracking_number
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK008',
            MESSAGE = format('Parcel %s does not exist', p_tracking_number);
    END IF;

    IF v_parcel_status <> 'IN_TRANSIT' THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK005',
            MESSAGE = format('Parcel %s cannot be deposited while %s', p_tracking_number, v_parcel_status);
    END IF;

    PERFORM fn_require_courier_access(p_tracking_number, p_courier_id, 'DELIVERY');
    PERFORM fn_require_compartment_available(p_tracking_number, p_compartment_id);
    PERFORM fn_require_parcel_fits(p_tracking_number, p_compartment_id);

    UPDATE parcels
    SET status = 'STORED_IN_LOCKER', compartment_id = p_compartment_id, stored_at = now()
    WHERE tracking_number = p_tracking_number;

    UPDATE compartments
    SET state = 'OCCUPIED', is_locked = TRUE
    WHERE compartment_id = p_compartment_id;

    UPDATE courier_assignments
    SET status = 'COMPLETED', completed_at = now()
    WHERE tracking_number = p_tracking_number AND purpose = 'DELIVERY' AND status = 'ACTIVE';

    out_pin_expiry := fn_issue_pickup_pin(p_tracking_number);

    INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
    VALUES (
        'compartment',
        p_compartment_id,
        'DOOR_CLOSED',
        jsonb_build_object('parcel', p_tracking_number, 'courier', p_courier_id)
    );

    IF p_door_closed_confirmed IS NOT TRUE THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK006',
            MESSAGE = format('Door sensor did not confirm that compartment %s is closed', p_compartment_id);
    END IF;
END;
$$;
