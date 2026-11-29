CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE OR REPLACE FUNCTION fn_generate_pickup_pin()
RETURNS TEXT AS $$
    SELECT lpad(((('x' || encode(gen_random_bytes(4), 'hex'))::BIT(32)::BIGINT) % 1000000)::TEXT, 6, '0');
$$ LANGUAGE sql VOLATILE;

CREATE OR REPLACE FUNCTION fn_hash_pickup_pin(p_pin TEXT)
RETURNS TEXT AS $$
    SELECT crypt(p_pin, gen_salt('bf'));
$$ LANGUAGE sql VOLATILE;

CREATE OR REPLACE FUNCTION fn_matches_pickup_pin(p_pin TEXT, p_pin_hash TEXT)
RETURNS BOOLEAN AS $$
    SELECT crypt(p_pin, p_pin_hash) = p_pin_hash;
$$ LANGUAGE sql STABLE STRICT;

CREATE OR REPLACE FUNCTION fn_issue_pickup_pin(p_tracking_number VARCHAR)
RETURNS TIMESTAMPTZ AS $$
DECLARE
    v_recipient_id  UUID;
    v_pin           TEXT := fn_generate_pickup_pin();
    v_expires_at    TIMESTAMPTZ := now() + INTERVAL '72 hours';
BEGIN
    SELECT recipient_id INTO v_recipient_id
    FROM parcels
    WHERE tracking_number = p_tracking_number;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = 'LK008',
            MESSAGE = format('Parcel %s does not exist', p_tracking_number);
    END IF;

    UPDATE pickup_pins
    SET status = 'REVOKED'
    WHERE tracking_number = p_tracking_number AND status = 'ACTIVE';

    INSERT INTO pickup_pins (tracking_number, pin_hash, expires_at)
    VALUES (p_tracking_number, fn_hash_pickup_pin(v_pin), v_expires_at);

    INSERT INTO notification_outbox (tracking_number, recipient_id, kind, payload)
    VALUES (
        p_tracking_number,
        v_recipient_id,
        'PIN_ISSUED',
        jsonb_build_object('pin', v_pin, 'expires_at', v_expires_at)
    );

    RETURN v_expires_at;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION fn_record_failed_pin_attempt()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO audit_event_log (entity_name, entity_id, event_type, details)
    VALUES (
        'parcel',
        NEW.tracking_number,
        'PIN_ATTEMPT_FAILED',
        jsonb_build_object('failed_attempts', NEW.failed_attempts)
    );

    IF NEW.failed_attempts >= 3 THEN
        UPDATE parcels
        SET status = 'SECURITY_LOCKED'
        WHERE tracking_number = NEW.tracking_number AND status = 'STORED_IN_LOCKER';
    END IF;

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_pickup_pins_count_failed_attempts ON pickup_pins;
CREATE TRIGGER trg_pickup_pins_count_failed_attempts
    AFTER UPDATE OF failed_attempts ON pickup_pins
    FOR EACH ROW
    WHEN (NEW.failed_attempts > OLD.failed_attempts)
    EXECUTE FUNCTION fn_record_failed_pin_attempt();
