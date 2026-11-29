CREATE OR REPLACE FUNCTION sp_claim_notifications(p_batch_size INT)
RETURNS TABLE (
    notification_id BIGINT,
    tracking_number VARCHAR,
    kind            notification_kind,
    payload         JSONB,
    recipient_name  VARCHAR,
    recipient_phone VARCHAR,
    recipient_email VARCHAR,
    attempts        INT
) AS $$
    WITH claimable AS (
        SELECT outbox.notification_id
        FROM notification_outbox AS outbox
        WHERE outbox.status = 'PENDING'
           OR (outbox.status = 'CLAIMED' AND outbox.claimed_at < now() - INTERVAL '5 minutes')
        ORDER BY outbox.created_at, outbox.notification_id
        LIMIT GREATEST(COALESCE(p_batch_size, 0), 0)
        FOR UPDATE SKIP LOCKED
    )
    UPDATE notification_outbox AS outbox
    SET status = 'CLAIMED', claimed_at = now(), attempts = outbox.attempts + 1
    FROM claimable, customers AS recipient
    WHERE outbox.notification_id = claimable.notification_id
      AND recipient.customer_id = outbox.recipient_id
    RETURNING
        outbox.notification_id,
        outbox.tracking_number,
        outbox.kind,
        outbox.payload,
        recipient.full_name,
        recipient.phone_number,
        recipient.email,
        outbox.attempts;
$$ LANGUAGE sql VOLATILE;

CREATE OR REPLACE PROCEDURE sp_complete_notification(IN p_notification_id BIGINT)
LANGUAGE sql
AS $$
    UPDATE notification_outbox
    SET status = 'SENT', completed_at = now(), payload = payload - 'pin'
    WHERE notification_id = p_notification_id AND status = 'CLAIMED';
$$;

CREATE OR REPLACE PROCEDURE sp_fail_notification(IN p_notification_id BIGINT)
LANGUAGE sql
AS $$
    UPDATE notification_outbox
    SET status = CASE WHEN attempts >= 5 THEN 'FAILED'::notification_status ELSE 'PENDING'::notification_status END,
        completed_at = CASE WHEN attempts >= 5 THEN now() END,
        payload = CASE WHEN attempts >= 5 THEN payload - 'pin' ELSE payload END
    WHERE notification_id = p_notification_id AND status = 'CLAIMED';
$$;
