\set ON_ERROR_STOP on
\set VERBOSITY verbose
\set sender 'd0000001-0000-0000-0000-000000000001'
\set recipient 'd0000002-0000-0000-0000-000000000002'
\set courier 'c0000001-0000-0000-0000-000000000001'

SELECT 'DEMO-ROLLBACK-' || to_char(clock_timestamp(), 'HH24MISSMS') AS tracking \gset

\echo '--- Preparing a parcel that a courier carries to WAW-001'
INSERT INTO parcels (tracking_number, sender_id, recipient_id, target_station_id, weight_kg, width_cm, height_cm, depth_cm)
VALUES (:'tracking', :'sender', :'recipient', 'WAW-001', 2.5, 30, 15, 40);
INSERT INTO courier_assignments (tracking_number, courier_id, purpose) VALUES (:'tracking', :'courier', 'DELIVERY');
UPDATE parcels SET status = 'ASSIGNED_TO_COURIER' WHERE tracking_number = :'tracking';
UPDATE parcels SET status = 'IN_TRANSIT' WHERE tracking_number = :'tracking';

SELECT compartment_id AS compartment
FROM compartments
WHERE station_id = 'WAW-001' AND state = 'AVAILABLE' AND fn_parcel_fits_compartment(:'tracking', compartment_id)
ORDER BY compartment_id
LIMIT 1 \gset

\echo '--- Before the deposit'
SELECT p.status AS parcel, c.state AS compartment, a.status AS assignment,
       (SELECT count(*) FROM pickup_pins WHERE tracking_number = :'tracking') AS pins,
       (SELECT count(*) FROM notification_outbox WHERE tracking_number = :'tracking') AS notifications,
       (SELECT count(*) FROM audit_event_log) AS audit_rows
FROM parcels AS p
JOIN courier_assignments AS a ON a.tracking_number = p.tracking_number
JOIN compartments AS c ON c.compartment_id = :'compartment'
WHERE p.tracking_number = :'tracking';

\echo '--- BEGIN, deposit where the door sensor does not confirm: expect error LK006'
\set ON_ERROR_STOP off
BEGIN;
CALL sp_deposit_parcel(:'tracking', :'compartment', :'courier', FALSE, NULL);
COMMIT;
\set ON_ERROR_STOP on

\echo '--- After the failure: nothing from the deposit remains'
SELECT p.status AS parcel, c.state AS compartment, a.status AS assignment,
       (SELECT count(*) FROM pickup_pins WHERE tracking_number = :'tracking') AS pins,
       (SELECT count(*) FROM notification_outbox WHERE tracking_number = :'tracking') AS notifications,
       (SELECT count(*) FROM audit_event_log) AS audit_rows
FROM parcels AS p
JOIN courier_assignments AS a ON a.tracking_number = p.tracking_number
JOIN compartments AS c ON c.compartment_id = :'compartment'
WHERE p.tracking_number = :'tracking';
