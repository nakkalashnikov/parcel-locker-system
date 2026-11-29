\set ON_ERROR_STOP on
\set sender 'd0000001-0000-0000-0000-000000000001'
\set recipient 'd0000002-0000-0000-0000-000000000002'
\set courier 'c0000001-0000-0000-0000-000000000001'

SELECT 'DEMO-ROLES-' || to_char(clock_timestamp(), 'HH24MISSMS') AS tracking \gset

\echo '--- The owner prepares a parcel that a courier carries to WAW-001'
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

\echo '--- Connected as station_app: direct access is refused'
\connect - station_app

DO $$
BEGIN
    UPDATE parcels SET status = status;
    RAISE EXCEPTION 'station_app must not update parcels';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: station_app cannot update parcels';
END
$$;

DO $$
BEGIN
    PERFORM count(*) FROM pickup_pins;
    RAISE EXCEPTION 'station_app must not read pickup PINs';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: station_app cannot read pickup_pins';
END
$$;

DO $$
BEGIN
    PERFORM fn_issue_pickup_pin('ANY');
    RAISE EXCEPTION 'station_app must not call internal functions';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: station_app cannot call fn_issue_pickup_pin';
END
$$;

DO $$
BEGIN
    PERFORM * FROM sp_claim_notifications(1);
    RAISE EXCEPTION 'station_app must not call hub routines';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: station_app cannot claim notifications';
END
$$;

\echo '--- Connected as station_app: its own procedure works'
CALL sp_deposit_parcel(:'tracking', :'compartment', :'courier', TRUE, NULL);

\echo '--- Connected as hub_app: direct access is refused, its own routines work'
\connect - hub_app

DO $$
BEGIN
    UPDATE notification_outbox SET status = 'SENT';
    RAISE EXCEPTION 'hub_app must not update the outbox directly';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: hub_app cannot update notification_outbox';
END
$$;

DO $$
DECLARE
    v_pin_expiry TIMESTAMPTZ;
BEGIN
    CALL sp_deposit_parcel('ANY', 'ANY', NULL, TRUE, v_pin_expiry);
    RAISE EXCEPTION 'hub_app must not call station procedures';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'refused: hub_app cannot deposit a parcel';
END
$$;

SELECT notification_id AS claimed, kind, recipient_email, attempts
FROM sp_claim_notifications(1000)
WHERE tracking_number = :'tracking' \gset
\echo 'claimed notification' :claimed 'for' :recipient_email
CALL sp_complete_notification(:claimed);

\echo '--- The owner checks the result: sent, PIN erased, the audit names the application role'
\connect - locker_owner
SELECT status, payload ? 'pin' AS still_holds_pin FROM notification_outbox WHERE notification_id = :claimed;
SELECT DISTINCT actor_role FROM audit_event_log WHERE entity_id = :'tracking' AND details ->> 'to' = 'STORED_IN_LOCKER';
