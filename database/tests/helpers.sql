BEGIN;

CREATE TEMP TABLE check_results (case_name TEXT, passed BOOLEAN, detail TEXT);

CREATE FUNCTION pg_temp.expect_error(case_name TEXT, statement TEXT, expected_state TEXT) RETURNS VOID AS $$
BEGIN
    BEGIN
        EXECUTE statement;
        INSERT INTO check_results VALUES (case_name, FALSE, 'statement succeeded but must fail');
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO check_results VALUES (case_name, SQLSTATE = expected_state, SQLSTATE || ' ' || SQLERRM);
    END;
END
$$ LANGUAGE plpgsql;

CREATE FUNCTION pg_temp.expect_success(case_name TEXT, statement TEXT) RETURNS VOID AS $$
BEGIN
    BEGIN
        EXECUTE statement;
        INSERT INTO check_results VALUES (case_name, TRUE, 'ok');
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO check_results VALUES (case_name, FALSE, SQLSTATE || ' ' || SQLERRM);
    END;
END
$$ LANGUAGE plpgsql;

CREATE FUNCTION pg_temp.expect_true(case_name TEXT, condition BOOLEAN) RETURNS VOID AS $$
    INSERT INTO check_results VALUES (case_name, COALESCE(condition, FALSE), COALESCE(condition::TEXT, 'null'));
$$ LANGUAGE sql;

INSERT INTO compartment_tier_specs (tier, max_weight_kg, width_cm, height_cm, depth_cm) VALUES
('SMALL', 5, 41, 8, 64),
('MEDIUM', 15, 41, 19, 64),
('LARGE', 25, 41, 38, 64),
('REFRIGERATED', 12, 41, 25, 64)
ON CONFLICT (tier) DO UPDATE SET
    max_weight_kg = EXCLUDED.max_weight_kg,
    width_cm = EXCLUDED.width_cm,
    height_cm = EXCLUDED.height_cm,
    depth_cm = EXCLUDED.depth_cm;

INSERT INTO stations (station_id, name, address, latitude, longitude) VALUES
('TST-001', 'Test station', 'Marszalkowska', 52.2319, 21.0067),
('TST-002', 'Test neighbour', 'Zlota', 52.2315, 21.0028),
('TST-FAR', 'Test far station', 'Florianska', 50.0632, 19.9398);

INSERT INTO compartments (compartment_id, station_id, tier) VALUES
('TST-001-A01', 'TST-001', 'SMALL'),
('TST-001-B01', 'TST-001', 'MEDIUM'),
('TST-001-B02', 'TST-001', 'MEDIUM'),
('TST-001-C01', 'TST-001', 'LARGE'),
('TST-001-R01', 'TST-001', 'REFRIGERATED'),
('TST-002-B01', 'TST-002', 'MEDIUM');

INSERT INTO customers (customer_id, full_name, phone_number, email) VALUES
('10000000-0000-0000-0000-000000000001', 'Test sender', '+48 000 000 001', 'sender@test.pl'),
('10000000-0000-0000-0000-000000000002', 'Test recipient', '+48 000 000 002', 'recipient@test.pl');

INSERT INTO couriers (courier_id, full_name, phone_number, shift_status) VALUES
('20000000-0000-0000-0000-000000000001', 'Test courier', '+48 000 000 011', 'ON_DUTY'),
('20000000-0000-0000-0000-000000000002', 'Other courier', '+48 000 000 012', 'ON_DUTY');

UPDATE notification_outbox SET status = 'SENT' WHERE status IN ('PENDING', 'CLAIMED');

CREATE FUNCTION pg_temp.add_parcel(
    tracking TEXT,
    width    NUMERIC DEFAULT 30,
    height   NUMERIC DEFAULT 15,
    depth    NUMERIC DEFAULT 40,
    weight   NUMERIC DEFAULT 2,
    cold     BOOLEAN DEFAULT FALSE
) RETURNS VOID AS $$
    INSERT INTO parcels (tracking_number, sender_id, recipient_id, target_station_id, weight_kg, width_cm, height_cm, depth_cm, requires_refrigeration)
    VALUES (tracking, '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'TST-001', weight, width, height, depth, cold);
$$ LANGUAGE sql;

CREATE FUNCTION pg_temp.add_parcel_in_transit(tracking TEXT, width NUMERIC DEFAULT 30) RETURNS VOID AS $$
    SELECT pg_temp.add_parcel(tracking, width);
    INSERT INTO courier_assignments (tracking_number, courier_id, purpose)
    VALUES (tracking, '20000000-0000-0000-0000-000000000001', 'DELIVERY');
    UPDATE parcels SET status = 'ASSIGNED_TO_COURIER' WHERE tracking_number = tracking;
    UPDATE parcels SET status = 'IN_TRANSIT' WHERE tracking_number = tracking;
$$ LANGUAGE sql;
