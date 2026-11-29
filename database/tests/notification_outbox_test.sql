SELECT pg_temp.add_parcel('N-1');
INSERT INTO notification_outbox (tracking_number, recipient_id, kind, payload)
SELECT 'N-1', '10000000-0000-0000-0000-000000000002', 'PIN_ISSUED', '{"pin": "123456"}'
FROM generate_series(1, 3);

CREATE TEMP TABLE ids AS
SELECT notification_id, row_number() OVER (ORDER BY notification_id) AS position
FROM notification_outbox WHERE tracking_number = 'N-1';

CREATE FUNCTION pg_temp.id_at(wanted INT) RETURNS BIGINT AS $$
    SELECT notification_id FROM ids WHERE position = wanted;
$$ LANGUAGE sql;

CREATE FUNCTION pg_temp.state_of(wanted INT) RETURNS TEXT AS $$
    SELECT concat_ws(' ', status, attempts, payload ? 'pin') FROM notification_outbox WHERE notification_id = pg_temp.id_at(wanted);
$$ LANGUAGE sql;

SELECT pg_temp.expect_true('a batch size of zero claims nothing', count(*) = 0) FROM sp_claim_notifications(0);
SELECT pg_temp.expect_true('a missing batch size claims nothing', count(*) = 0) FROM sp_claim_notifications(NULL);
SELECT pg_temp.expect_true('claiming returns the contact details', count(*) = 3 AND bool_and(recipient_email = 'recipient@test.pl'))
FROM sp_claim_notifications(10);
SELECT pg_temp.expect_true('claimed rows are not handed out twice', count(*) = 0) FROM sp_claim_notifications(10);

CALL sp_complete_notification(pg_temp.id_at(1));
SELECT pg_temp.expect_true('completion marks sent and erases the pin', pg_temp.state_of(1) = 'SENT 1 f');
CALL sp_fail_notification(pg_temp.id_at(1));
SELECT pg_temp.expect_true('a sent notification cannot be failed', pg_temp.state_of(1) = 'SENT 1 f');

CALL sp_fail_notification(pg_temp.id_at(2));
SELECT pg_temp.expect_true('a failure returns it to the queue with the pin', pg_temp.state_of(2) = 'PENDING 1 t');
UPDATE notification_outbox SET attempts = 4 WHERE notification_id = pg_temp.id_at(2);
SELECT count(*) FROM sp_claim_notifications(10);
CALL sp_fail_notification(pg_temp.id_at(2));
SELECT pg_temp.expect_true('the fifth failure gives up and erases the pin', pg_temp.state_of(2) = 'FAILED 5 f');

UPDATE notification_outbox SET claimed_at = now() - INTERVAL '6 minutes' WHERE notification_id = pg_temp.id_at(3);
SELECT pg_temp.expect_true('an abandoned claim is taken over', count(*) = 1 AND bool_and(notification_id = pg_temp.id_at(3)))
FROM sp_claim_notifications(10);
