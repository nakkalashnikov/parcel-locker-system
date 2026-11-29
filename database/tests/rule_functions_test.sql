SELECT pg_temp.add_parcel('F-SMALL', 10, 10, 10, 1);
SELECT pg_temp.add_parcel('F-WIDTH', 41, 10, 10, 1);
SELECT pg_temp.add_parcel('F-HEIGHT', 10, 19, 10, 1);
SELECT pg_temp.add_parcel('F-DEPTH', 10, 10, 64, 1);
SELECT pg_temp.add_parcel('F-WEIGHT', 10, 10, 10, 15);
SELECT pg_temp.add_parcel('F-UNDER', 40.99, 18.99, 63.99, 14.99);
SELECT pg_temp.add_parcel('F-COLD', 10, 10, 10, 1, TRUE);

SELECT pg_temp.expect_true('BR1 just under every limit fits', fn_parcel_fits_compartment('F-UNDER', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 exact width is rejected', NOT fn_parcel_fits_compartment('F-WIDTH', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 exact height is rejected', NOT fn_parcel_fits_compartment('F-HEIGHT', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 exact depth is rejected', NOT fn_parcel_fits_compartment('F-DEPTH', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 exact weight is rejected', NOT fn_parcel_fits_compartment('F-WEIGHT', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 cold parcel is rejected by an ordinary compartment', NOT fn_parcel_fits_compartment('F-COLD', 'TST-001-B01'));
SELECT pg_temp.expect_true('BR1 cold parcel fits a refrigerated compartment', fn_parcel_fits_compartment('F-COLD', 'TST-001-R01'));
SELECT pg_temp.expect_true('BR1 ordinary parcel may use a refrigerated compartment', fn_parcel_fits_compartment('F-SMALL', 'TST-001-R01'));
SELECT pg_temp.expect_error('BR1 misfit raises LK002', $s$SELECT fn_require_parcel_fits('F-WIDTH', 'TST-001-B01')$s$, 'LK002');
SELECT pg_temp.expect_error('BR1 unknown parcel raises LK008', $s$SELECT fn_require_parcel_fits('NOPE', 'TST-001-B01')$s$, 'LK008');
SELECT pg_temp.expect_error('BR1 unknown compartment raises LK001', $s$SELECT fn_require_parcel_fits('F-SMALL', 'NOPE')$s$, 'LK001');

SELECT pg_temp.expect_true('BR3 generated pins are six digits', bool_and(pin ~ '^[0-9]{6}$'))
FROM (SELECT fn_generate_pickup_pin() AS pin FROM generate_series(1, 500)) AS samples;
CREATE TEMP TABLE hashed AS SELECT fn_hash_pickup_pin('012345') AS pin_hash;
SELECT pg_temp.expect_true('BR3 hash does not contain the pin', position('012345' IN pin_hash) = 0) FROM hashed;
SELECT pg_temp.expect_true('BR3 right pin matches', fn_matches_pickup_pin('012345', pin_hash)) FROM hashed;
SELECT pg_temp.expect_true('BR3 wrong pin does not match', NOT fn_matches_pickup_pin('012346', pin_hash)) FROM hashed;
SELECT pg_temp.expect_true('BR3 issued pin expires in 72 hours', fn_issue_pickup_pin('F-SMALL') = now() + INTERVAL '72 hours');
SELECT pg_temp.expect_true('BR3 outbox pin matches the stored hash', fn_matches_pickup_pin(outbox.payload ->> 'pin', pins.pin_hash))
FROM notification_outbox AS outbox JOIN pickup_pins AS pins USING (tracking_number) WHERE outbox.tracking_number = 'F-SMALL';
SELECT fn_issue_pickup_pin('F-SMALL');
SELECT pg_temp.expect_true('BR3 a new pin revokes the previous one', count(*) FILTER (WHERE status = 'ACTIVE') = 1 AND count(*) FILTER (WHERE status = 'REVOKED') = 1)
FROM pickup_pins WHERE tracking_number = 'F-SMALL';

INSERT INTO courier_assignments (tracking_number, courier_id, purpose) VALUES ('F-SMALL', '20000000-0000-0000-0000-000000000001', 'DELIVERY');
SELECT pg_temp.expect_success('BR4 assigned courier on duty passes', $s$SELECT fn_require_courier_access('F-SMALL', '20000000-0000-0000-0000-000000000001', 'DELIVERY')$s$);
SELECT pg_temp.expect_error('BR4 other courier raises LK003', $s$SELECT fn_require_courier_access('F-SMALL', '20000000-0000-0000-0000-000000000002', 'DELIVERY')$s$, 'LK003');
SELECT pg_temp.expect_error('BR4 other purpose raises LK003', $s$SELECT fn_require_courier_access('F-SMALL', '20000000-0000-0000-0000-000000000001', 'RETURN')$s$, 'LK003');
UPDATE couriers SET shift_status = 'OFF_DUTY' WHERE courier_id = '20000000-0000-0000-0000-000000000001';
SELECT pg_temp.expect_error('BR4 courier off duty raises LK004', $s$SELECT fn_require_courier_access('F-SMALL', '20000000-0000-0000-0000-000000000001', 'DELIVERY')$s$, 'LK004');

SELECT pg_temp.expect_error('illegal transition raises LK005', $s$UPDATE parcels SET status = 'DELIVERED' WHERE tracking_number = 'F-SMALL'$s$, 'LK005');
SELECT pg_temp.expect_success('legal transition is accepted', $s$UPDATE parcels SET status = 'ASSIGNED_TO_COURIER' WHERE tracking_number = 'F-SMALL'$s$);
SELECT pg_temp.expect_success('the same status again is not a transition', $s$UPDATE parcels SET status = 'ASSIGNED_TO_COURIER' WHERE tracking_number = 'F-SMALL'$s$);
