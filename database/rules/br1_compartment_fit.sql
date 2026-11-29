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

CREATE OR REPLACE FUNCTION fn_reject_parcel_that_does_not_fit()
RETURNS TRIGGER AS $$
BEGIN
    PERFORM fn_require_parcel_fits(NEW.tracking_number, NEW.compartment_id);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_parcels_check_compartment_fit ON parcels;
CREATE TRIGGER trg_parcels_check_compartment_fit
    AFTER INSERT OR UPDATE OF compartment_id, weight_kg, width_cm, height_cm, depth_cm, requires_refrigeration ON parcels
    FOR EACH ROW
    WHEN (NEW.compartment_id IS NOT NULL)
    EXECUTE FUNCTION fn_reject_parcel_that_does_not_fit();
