CREATE OR REPLACE FUNCTION fn_parcel_fits_compartment(p_tracking_number VARCHAR, p_compartment_id VARCHAR)
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1
        FROM parcels AS parcel
        JOIN compartments AS compartment ON compartment.compartment_id = p_compartment_id
        JOIN compartment_tier_specs AS spec ON spec.tier = compartment.tier
        WHERE parcel.tracking_number = p_tracking_number
          AND parcel.weight_kg < spec.max_weight_kg
          AND parcel.width_cm < spec.width_cm
          AND parcel.height_cm < spec.height_cm
          AND parcel.depth_cm < spec.depth_cm
          AND (NOT parcel.requires_refrigeration OR compartment.tier = 'REFRIGERATED')
    );
$$ LANGUAGE sql STABLE;

CREATE OR REPLACE FUNCTION fn_require_parcel_fits(p_tracking_number VARCHAR, p_compartment_id VARCHAR)
RETURNS VOID AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM parcels WHERE tracking_number = p_tracking_number) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK008',
            MESSAGE = format('Parcel %s does not exist', p_tracking_number);
    END IF;

    IF NOT EXISTS (SELECT 1 FROM compartments WHERE compartment_id = p_compartment_id) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK001',
            MESSAGE = format('Compartment %s does not exist', p_compartment_id);
    END IF;

    IF NOT fn_parcel_fits_compartment(p_tracking_number, p_compartment_id) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK002',
            MESSAGE = format('Parcel %s does not fit compartment %s', p_tracking_number, p_compartment_id);
    END IF;
END;
$$ LANGUAGE plpgsql STABLE;
