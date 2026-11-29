CREATE OR REPLACE FUNCTION fn_station_distance_km(p_station_id VARCHAR, p_other_station_id VARCHAR)
RETURNS NUMERIC AS $$
    SELECT round(
        (2 * 6371 * asin(sqrt(
            power(sin(radians(other.latitude - station.latitude) / 2), 2)
            + cos(radians(station.latitude)) * cos(radians(other.latitude))
              * power(sin(radians(other.longitude - station.longitude) / 2), 2)
        )))::NUMERIC,
        3
    )
    FROM stations AS station
    CROSS JOIN stations AS other
    WHERE station.station_id = p_station_id AND other.station_id = p_other_station_id;
$$ LANGUAGE sql STABLE;

CREATE OR REPLACE FUNCTION fn_reject_distant_fallback()
RETURNS TRIGGER AS $$
BEGIN
    IF fn_station_distance_km(NEW.station_id, NEW.fallback_station_id) > 3 THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK007',
            MESSAGE = format('Station %s is more than 3 km from station %s', NEW.fallback_station_id, NEW.station_id);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_station_fallbacks_check_distance ON station_fallbacks;
CREATE TRIGGER trg_station_fallbacks_check_distance
    BEFORE INSERT OR UPDATE ON station_fallbacks
    FOR EACH ROW EXECUTE FUNCTION fn_reject_distant_fallback();
