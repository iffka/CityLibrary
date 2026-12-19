SET search_path TO city_library, public;

CREATE OR REPLACE FUNCTION city_library.loan_guard()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_reason TEXT;
    v_end DATE;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.issue_date <> CURRENT_DATE OR NEW.return_date IS NOT NULL THEN
            RAISE EXCEPTION 'A new loan must start today with no return date';
        END IF;
        v_reason := city_library.issue_reason(NEW.reader_id, NEW.book_id, NEW.subscription_id);
        IF v_reason IS NOT NULL THEN
            RAISE EXCEPTION 'Cannot issue book: %', v_reason;
        END IF;
        SELECT end_date INTO v_end FROM city_library.subscriptions WHERE id = NEW.subscription_id;
        IF NEW.due_date IS NULL OR NEW.due_date NOT BETWEEN CURRENT_DATE AND v_end THEN
            RAISE EXCEPTION 'Due date must be between today and the subscription end date';
        END IF;
    ELSE
        IF NEW.id <> OLD.id OR NEW.reader_id <> OLD.reader_id OR NEW.book_id <> OLD.book_id
           OR NEW.subscription_id <> OLD.subscription_id OR NEW.issue_date <> OLD.issue_date
           OR NEW.due_date <> OLD.due_date THEN
            RAISE EXCEPTION 'Only the return date can be updated';
        END IF;
        IF OLD.return_date IS NOT NULL AND NEW.return_date IS DISTINCT FROM OLD.return_date THEN
            RAISE EXCEPTION 'Return date is final';
        END IF;
        IF NEW.return_date IS NOT NULL AND NEW.return_date <> CURRENT_DATE
           AND OLD.return_date IS NULL THEN
            RAISE EXCEPTION 'Return date must be today';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER loan_check
BEFORE INSERT OR UPDATE ON loans
FOR EACH ROW EXECUTE FUNCTION city_library.loan_guard();

CREATE OR REPLACE FUNCTION city_library.close_reservation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    UPDATE city_library.reservations SET status = 'выполнена'
    WHERE book_id = NEW.book_id AND reader_id = NEW.reader_id AND status = 'в очереди';
    RETURN NEW;
END;
$$;
CREATE TRIGGER reservation_after_loan
AFTER INSERT ON loans
FOR EACH ROW EXECUTE FUNCTION city_library.close_reservation();

CREATE OR REPLACE FUNCTION city_library.reservation_guard()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_copies INTEGER;
    v_busy INTEGER;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.id <> OLD.id OR NEW.book_id <> OLD.book_id OR NEW.reader_id <> OLD.reader_id
           OR NEW.reserved_at <> OLD.reserved_at THEN
            RAISE EXCEPTION 'Cannot change the reservation or its place in the queue';
        END IF;
        IF OLD.status <> 'в очереди' AND NEW.status <> OLD.status THEN
            RAISE EXCEPTION 'Cannot reopen a closed reservation';
        END IF;
    END IF;
    IF TG_OP = 'INSERT' AND NEW.status = 'в очереди' THEN
        SELECT copies_count INTO v_copies FROM city_library.books WHERE id = NEW.book_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Book not found';
        END IF;
        SELECT COUNT(*) INTO v_busy FROM city_library.loans
        WHERE book_id = NEW.book_id AND return_date IS NULL;
        IF v_busy < v_copies THEN
            RAISE EXCEPTION 'Copies available. No reservation needed';
        END IF;
        IF EXISTS (SELECT 1 FROM city_library.loans
                   WHERE book_id = NEW.book_id AND reader_id = NEW.reader_id AND return_date IS NULL) THEN
            RAISE EXCEPTION 'The reader already has this book';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER reservation_check
BEFORE INSERT OR UPDATE ON reservations
FOR EACH ROW EXECUTE FUNCTION city_library.reservation_guard();

CREATE OR REPLACE FUNCTION city_library.event_guard()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_event RECORD;
    v_count INTEGER;
BEGIN
    SELECT event_time, max_readers INTO v_event FROM city_library.events WHERE id = NEW.event_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF TG_OP = 'INSERT' THEN
        IF v_event.event_time <= CURRENT_TIMESTAMP THEN
            RAISE EXCEPTION 'Registration closed';
        END IF;
        SELECT COUNT(*) INTO v_count FROM city_library.event_readers WHERE event_id = NEW.event_id;
        IF v_count >= v_event.max_readers THEN
            RAISE EXCEPTION 'Event is full';
        END IF;
    ELSE
        IF NEW.event_id <> OLD.event_id OR NEW.reader_id <> OLD.reader_id THEN
            RAISE EXCEPTION 'Cancel the registration before changing it';
        END IF;
    END IF;
    IF NEW.attended AND v_event.event_time > CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'Cannot mark attendance before the event';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER event_reader_check
BEFORE INSERT OR UPDATE ON event_readers
FOR EACH ROW EXECUTE FUNCTION city_library.event_guard();

CREATE OR REPLACE FUNCTION city_library.subscription_reader_guard()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_type VARCHAR(20);
BEGIN
    SELECT t.name INTO v_type
    FROM city_library.subscriptions s
    JOIN city_library.subscription_types t ON t.id = s.type_id
    WHERE s.id = NEW.subscription_id;
    IF v_type <> 'семейный' AND EXISTS (
        SELECT 1 FROM city_library.subscription_readers WHERE subscription_id = NEW.subscription_id
    ) THEN
        RAISE EXCEPTION 'Only family subscriptions can be shared';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER subscription_reader_check
BEFORE INSERT ON subscription_readers
FOR EACH ROW EXECUTE FUNCTION city_library.subscription_reader_guard();
