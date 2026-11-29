CREATE FUNCTION pg_temp.footprint() RETURNS TEXT AS $$
    SELECT concat_ws('/',
        (SELECT string_agg(tracking_number || status || COALESCE(compartment_id, '-'), ',' ORDER BY tracking_number) FROM parcels),
        (SELECT string_agg(compartment_id || state, ',' ORDER BY compartment_id) FROM compartments),
        (SELECT string_agg(assignment_id || status::TEXT, ',' ORDER BY assignment_id) FROM courier_assignments),
        (SELECT count(*) FROM pickup_pins),
        (SELECT count(*) FROM notification_outbox),
        (SELECT count(*) FROM audit_event_log));
$$ LANGUAGE sql;

CREATE FUNCTION pg_temp.deposit(case_name TEXT, tracking TEXT, compartment TEXT, courier INT, door BOOLEAN, expected TEXT) RETURNS VOID AS $$
DECLARE
    before_state TEXT := pg_temp.footprint();
BEGIN
    BEGIN
        EXECUTE format('CALL sp_deposit_parcel(%L, %L, %L, %L, NULL)', tracking, compartment,
            format('20000000-0000-0000-0000-00000000000%s', courier), door);
        INSERT INTO check_results VALUES (case_name, expected = 'OK', 'succeeded');
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO check_results VALUES (case_name, SQLSTATE = expected AND pg_temp.footprint() = before_state, SQLSTATE || ' ' || SQLERRM);
    END;
END
$$ LANGUAGE plpgsql;

SELECT pg_temp.add_parcel_in_transit('D-OK');
SELECT pg_temp.add_parcel_in_transit('D-OTHER');
SELECT pg_temp.add_parcel_in_transit('D-WIDE', 41);
SELECT pg_temp.add_parcel_in_transit('D-RESERVED');
SELECT pg_temp.add_parcel('D-CREATED');

SELECT pg_temp.deposit('unknown parcel', 'NOPE', 'TST-001-B01', 1, TRUE, 'LK008');
SELECT pg_temp.deposit('parcel not in transit', 'D-CREATED', 'TST-001-B01', 1, TRUE, 'LK005');
SELECT pg_temp.deposit('courier without assignment', 'D-OK', 'TST-001-B01', 2, TRUE, 'LK003');
UPDATE couriers SET shift_status = 'OFF_DUTY' WHERE courier_id = '20000000-0000-0000-0000-000000000001';
SELECT pg_temp.deposit('courier off duty', 'D-OK', 'TST-001-B01', 1, TRUE, 'LK004');
UPDATE couriers SET shift_status = 'ON_DUTY' WHERE courier_id = '20000000-0000-0000-0000-000000000001';
SELECT pg_temp.deposit('unknown compartment', 'D-OK', 'NOPE', 1, TRUE, 'LK001');
SELECT pg_temp.deposit('compartment at another station', 'D-OK', 'TST-002-B01', 1, TRUE, 'LK001');
UPDATE compartments SET state = 'MAINTENANCE' WHERE compartment_id = 'TST-001-B01';
SELECT pg_temp.deposit('compartment in maintenance', 'D-OK', 'TST-001-B01', 1, TRUE, 'LK001');
UPDATE compartments SET state = 'AVAILABLE' WHERE compartment_id = 'TST-001-B01';
UPDATE stations SET is_active = FALSE WHERE station_id = 'TST-001';
SELECT pg_temp.deposit('inactive station', 'D-OK', 'TST-001-B01', 1, TRUE, 'LK001');
UPDATE stations SET is_active = TRUE WHERE station_id = 'TST-001';
SELECT pg_temp.deposit('parcel too wide', 'D-WIDE', 'TST-001-B01', 1, TRUE, 'LK002');
SELECT pg_temp.deposit('unconfirmed door leaves no trace', 'D-OK', 'TST-001-B01', 1, FALSE, 'LK006');
SELECT pg_temp.deposit('unknown door state counts as unconfirmed', 'D-OK', 'TST-001-B01', 1, NULL, 'LK006');
SELECT pg_temp.deposit('successful deposit', 'D-OK', 'TST-001-B01', 1, TRUE, 'OK');
SELECT pg_temp.deposit('same parcel twice', 'D-OK', 'TST-001-B02', 1, TRUE, 'LK005');
SELECT pg_temp.deposit('occupied compartment', 'D-OTHER', 'TST-001-B01', 1, TRUE, 'LK001');

UPDATE compartments SET state = 'RESERVED' WHERE compartment_id = 'TST-001-B02';
UPDATE parcels SET compartment_id = 'TST-001-B02' WHERE tracking_number = 'D-RESERVED';
SELECT pg_temp.deposit('compartment reserved for another parcel', 'D-OTHER', 'TST-001-B02', 1, TRUE, 'LK001');
SELECT pg_temp.deposit('reserved parcel put elsewhere', 'D-RESERVED', 'TST-001-C01', 1, TRUE, 'LK001');
SELECT pg_temp.deposit('deposit into own reservation', 'D-RESERVED', 'TST-001-B02', 1, TRUE, 'OK');

SELECT pg_temp.expect_true('a deposit writes every record',
    parcel.status = 'STORED_IN_LOCKER' AND parcel.stored_at IS NOT NULL AND compartment.state = 'OCCUPIED' AND compartment.is_locked
    AND (SELECT status = 'COMPLETED' FROM courier_assignments WHERE tracking_number = 'D-OK')
    AND (SELECT count(*) = 1 FROM pickup_pins WHERE tracking_number = 'D-OK' AND status = 'ACTIVE')
    AND (SELECT count(*) = 1 FROM notification_outbox WHERE tracking_number = 'D-OK' AND kind = 'PIN_ISSUED')
    AND (SELECT count(*) = 1 FROM audit_event_log WHERE entity_id = 'TST-001-B01' AND event_type = 'DOOR_CLOSED'))
FROM parcels AS parcel JOIN compartments AS compartment USING (compartment_id) WHERE parcel.tracking_number = 'D-OK';
