SELECT pg_temp.add_parcel_in_transit('T-FIT');

SELECT pg_temp.expect_error('BR1 trigger rejects a too small compartment',
    $s$UPDATE parcels SET compartment_id = 'TST-001-A01' WHERE tracking_number = 'T-FIT'$s$, 'LK002');
SELECT pg_temp.expect_success('BR1 trigger accepts a fitting compartment',
    $s$UPDATE parcels SET compartment_id = 'TST-001-B01' WHERE tracking_number = 'T-FIT'$s$);
SELECT pg_temp.expect_error('BR1 trigger rejects growing a placed parcel',
    $s$UPDATE parcels SET height_cm = 19 WHERE tracking_number = 'T-FIT'$s$, 'LK002');
UPDATE parcels SET compartment_id = NULL WHERE tracking_number = 'T-FIT';
CALL sp_deposit_parcel('T-FIT', 'TST-001-B01', '20000000-0000-0000-0000-000000000001', TRUE, NULL);

CREATE FUNCTION pg_temp.fail_once() RETURNS VOID AS $$
    UPDATE pickup_pins SET failed_attempts = failed_attempts + 1 WHERE tracking_number = 'T-FIT' AND status = 'ACTIVE';
$$ LANGUAGE sql;

CREATE FUNCTION pg_temp.status_now() RETURNS TEXT AS $$
    SELECT status::TEXT FROM parcels WHERE tracking_number = 'T-FIT';
$$ LANGUAGE sql;

SELECT pg_temp.fail_once();
SELECT pg_temp.fail_once();
SELECT pg_temp.expect_true('BR3 two failures keep the parcel stored', pg_temp.status_now() = 'STORED_IN_LOCKER');
UPDATE pickup_pins SET failed_attempts = 0 WHERE tracking_number = 'T-FIT' AND status = 'ACTIVE';
SELECT pg_temp.fail_once();
SELECT pg_temp.fail_once();
SELECT pg_temp.expect_true('BR3 only consecutive failures count', pg_temp.status_now() = 'STORED_IN_LOCKER');
SELECT pg_temp.fail_once();
SELECT pg_temp.expect_true('BR3 third consecutive failure locks the parcel', pg_temp.status_now() = 'SECURITY_LOCKED');
SELECT pg_temp.expect_true('BR3 every failure is in the audit log', count(*) = 5)
FROM audit_event_log WHERE entity_id = 'T-FIT' AND event_type = 'PIN_ATTEMPT_FAILED';
SELECT pg_temp.expect_error('BR3 a fourth attempt cannot be counted', $s$SELECT pg_temp.fail_once()$s$, '23514');

SELECT pg_temp.expect_true('BR5 neighbouring stations are under half a kilometre apart', fn_station_distance_km('TST-001', 'TST-002') BETWEEN 0.2 AND 0.5);
SELECT pg_temp.expect_true('BR5 distance is symmetric', fn_station_distance_km('TST-001', 'TST-FAR') = fn_station_distance_km('TST-FAR', 'TST-001'));
SELECT pg_temp.expect_success('BR5 near pair is accepted', $s$INSERT INTO station_fallbacks VALUES ('TST-001', 'TST-002')$s$);
SELECT pg_temp.expect_error('BR5 far pair is rejected', $s$INSERT INTO station_fallbacks VALUES ('TST-001', 'TST-FAR')$s$, 'LK007');
SELECT pg_temp.expect_error('BR5 moving a pair far away is rejected',
    $s$UPDATE station_fallbacks SET fallback_station_id = 'TST-FAR' WHERE station_id = 'TST-001'$s$, 'LK007');

SELECT pg_temp.expect_error('BR6 update is rejected', $s$UPDATE audit_event_log SET entity_id = 'x'$s$, 'LK009');
SELECT pg_temp.expect_error('BR6 delete is rejected', $s$DELETE FROM audit_event_log$s$, 'LK009');
SELECT pg_temp.expect_error('BR6 truncate is rejected', $s$TRUNCATE audit_event_log$s$, 'LK009');
