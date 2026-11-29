CREATE OR REPLACE FUNCTION fn_require_compartment_available(p_tracking_number VARCHAR, p_compartment_id VARCHAR)
RETURNS VOID AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM parcels AS parcel
        JOIN compartments AS compartment ON compartment.compartment_id = p_compartment_id
        JOIN stations AS station ON station.station_id = compartment.station_id
        WHERE parcel.tracking_number = p_tracking_number
          AND station.station_id = parcel.target_station_id
          AND station.is_active
          AND (
              (compartment.state = 'AVAILABLE' AND parcel.compartment_id IS NULL)
              OR (compartment.state = 'RESERVED' AND parcel.compartment_id = compartment.compartment_id)
          )
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK001',
            MESSAGE = format('Compartment %s is not available for parcel %s', p_compartment_id, p_tracking_number);
    END IF;
END;
$$ LANGUAGE plpgsql;
