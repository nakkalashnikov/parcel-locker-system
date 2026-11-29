SELECT pg_temp.add_parcel('S-PLAIN');
SELECT pg_temp.expect_success('stored parcel with a compartment is accepted',
    $s$INSERT INTO parcels (tracking_number, sender_id, recipient_id, target_station_id, compartment_id, status, stored_at, weight_kg, width_cm, height_cm, depth_cm)
       VALUES ('S-STORED', '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'TST-001', 'TST-001-B01', 'STORED_IN_LOCKER', now(), 1, 10, 10, 10)$s$);

SELECT pg_temp.expect_error('negative weight is rejected',
    $s$SELECT pg_temp.add_parcel('S-NEGATIVE', 30, 15, 40, -1)$s$, '23514');
SELECT pg_temp.expect_error('sender equal to recipient is rejected',
    $s$UPDATE parcels SET sender_id = recipient_id WHERE tracking_number = 'S-PLAIN'$s$, '23514');
SELECT pg_temp.expect_error('stored status without compartment is rejected',
    $s$INSERT INTO parcels (tracking_number, sender_id, recipient_id, target_station_id, status, weight_kg, width_cm, height_cm, depth_cm)
       VALUES ('S-NOWHERE', '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'TST-001', 'STORED_IN_LOCKER', 1, 10, 10, 10)$s$, '23514');
SELECT pg_temp.expect_error('two parcels in one compartment are rejected',
    $s$UPDATE parcels SET compartment_id = 'TST-001-B01' WHERE tracking_number = 'S-PLAIN'$s$, '23505');
SELECT pg_temp.expect_error('unknown status is rejected',
    $s$UPDATE parcels SET status = 'TELEPORTED' WHERE tracking_number = 'S-PLAIN'$s$, '22P02');
SELECT pg_temp.expect_error('station outside Poland is rejected',
    $s$INSERT INTO stations (station_id, name, address, latitude, longitude) VALUES ('TST-OUT', 'Berlin', 'Alexanderplatz', 52.52, 13.4)$s$, '23514');
SELECT pg_temp.expect_error('fallback to itself is rejected',
    $s$INSERT INTO station_fallbacks VALUES ('TST-001', 'TST-001')$s$, '23514');
SELECT pg_temp.expect_error('second active pin for a parcel is rejected',
    $s$INSERT INTO pickup_pins (tracking_number, pin_hash, expires_at) VALUES ('S-STORED', 'one', now() + INTERVAL '1 hour'), ('S-STORED', 'two', now() + INTERVAL '1 hour')$s$, '23505');
SELECT pg_temp.expect_success('revoked pin next to an active pin is accepted',
    $s$INSERT INTO pickup_pins (tracking_number, pin_hash, status, expires_at) VALUES ('S-STORED', 'old', 'REVOKED', now() + INTERVAL '1 hour'), ('S-STORED', 'new', 'ACTIVE', now() + INTERVAL '1 hour')$s$);
SELECT pg_temp.expect_error('pin expiring before issue is rejected',
    $s$INSERT INTO pickup_pins (tracking_number, pin_hash, expires_at) VALUES ('S-PLAIN', 'h', now() - INTERVAL '1 hour')$s$, '23514');
SELECT pg_temp.expect_error('two active delivery assignments are rejected',
    $s$INSERT INTO courier_assignments (tracking_number, courier_id, purpose) VALUES
       ('S-PLAIN', '20000000-0000-0000-0000-000000000001', 'DELIVERY'),
       ('S-PLAIN', '20000000-0000-0000-0000-000000000002', 'DELIVERY')$s$, '23505');
SELECT pg_temp.expect_success('delivery and return assignments together are accepted',
    $s$INSERT INTO courier_assignments (tracking_number, courier_id, purpose) VALUES
       ('S-PLAIN', '20000000-0000-0000-0000-000000000001', 'DELIVERY'),
       ('S-PLAIN', '20000000-0000-0000-0000-000000000002', 'RETURN')$s$);
SELECT pg_temp.expect_error('completed assignment without a time is rejected',
    $s$UPDATE courier_assignments SET status = 'COMPLETED' WHERE tracking_number = 'S-PLAIN'$s$, '23514');
SELECT pg_temp.expect_error('customer with parcels cannot be deleted',
    $s$DELETE FROM customers WHERE customer_id = '10000000-0000-0000-0000-000000000001'$s$, '23503');
SELECT pg_temp.expect_error('tier in use cannot be deleted',
    $s$DELETE FROM compartment_tier_specs WHERE tier = 'MEDIUM'$s$, '23503');
SELECT pg_temp.expect_error('invalid email is rejected',
    $s$INSERT INTO customers (full_name, phone_number, email) VALUES ('X', '+48 000 000 099', 'not-an-email')$s$, '23514');
SELECT pg_temp.expect_error('duplicate phone is rejected',
    $s$INSERT INTO customers (full_name, phone_number, email) VALUES ('X', '+48 000 000 001', 'other@test.pl')$s$, '23505');

UPDATE compartments SET is_locked = FALSE, updated_at = '2000-01-01' WHERE compartment_id = 'TST-001-A01';
SELECT pg_temp.expect_true('updated_at is refreshed by the trigger', updated_at > now() - INTERVAL '1 minute')
FROM compartments WHERE compartment_id = 'TST-001-A01';
