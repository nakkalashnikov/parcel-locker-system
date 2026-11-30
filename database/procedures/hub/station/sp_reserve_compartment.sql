CREATE OR REPLACE PROCEDURE sp_reserve_compartment(
    IN p_tracking_number VARCHAR,
    IN p_compartment_id  VARCHAR,
    IN p_courier_id      UUID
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
            MESSAGE = format('Parcel %s cannot be reserved while %s', p_tracking_number, v_parcel_status);
    END IF;

    PERFORM fn_require_courier_access(p_tracking_number, p_courier_id, 'DELIVERY');
    PERFORM fn_require_compartment_available(p_tracking_number, p_compartment_id);
    PERFORM fn_require_parcel_fits(p_tracking_number, p_compartment_id);

    UPDATE compartments
    SET state = 'RESERVED', is_locked = TRUE
    WHERE compartment_id = p_compartment_id;

    UPDATE parcels
    SET compartment_id = p_compartment_id
    WHERE tracking_number = p_tracking_number;
END;
$$;