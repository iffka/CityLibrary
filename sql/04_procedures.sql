SET search_path TO city_library, public;

CREATE OR REPLACE FUNCTION city_library.issue_reason(
    p_reader_id INTEGER, p_book_id INTEGER, p_subscription_id INTEGER
) RETURNS TEXT
LANGUAGE plpgsql AS $$
DECLARE
    v_copies INTEGER;
    v_count INTEGER;
    v_first_reader INTEGER;
    v_sub RECORD;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM city_library.readers WHERE id = p_reader_id) THEN
        RETURN 'Reader not found';
    END IF;
    SELECT copies_count INTO v_copies FROM city_library.books WHERE id = p_book_id;
    IF NOT FOUND THEN
        RETURN 'Book not found';
    END IF;

    SELECT s.start_date, s.end_date, s.blocked, t.book_limit INTO v_sub
    FROM city_library.subscriptions s
    JOIN city_library.subscription_types t ON t.id = s.type_id
    JOIN city_library.subscription_readers sr ON sr.subscription_id = s.id
    WHERE s.id = p_subscription_id AND sr.reader_id = p_reader_id;
    IF NOT FOUND THEN
        RETURN 'This subscription does not belong to the reader';
    END IF;
    IF CURRENT_DATE < v_sub.start_date OR CURRENT_DATE > v_sub.end_date THEN
        RETURN 'Subscription is not active today';
    END IF;
    IF v_sub.blocked THEN
        RETURN 'Subscription blocked until the fine is paid';
    END IF;

    SELECT COUNT(*) INTO v_count FROM city_library.loans
    WHERE book_id = p_book_id AND return_date IS NULL;
    IF v_count >= v_copies THEN
        RETURN 'No copies available';
    END IF;
    SELECT COUNT(*) INTO v_count FROM city_library.loans
    WHERE subscription_id = p_subscription_id AND return_date IS NULL;
    IF v_count >= v_sub.book_limit THEN
        RETURN 'Loan limit reached';
    END IF;

    -- Include overdue days since the last daily run.
    IF EXISTS (
        SELECT 1
        FROM city_library.loans l
        LEFT JOIN city_library.fines f ON f.loan_id = l.id
        WHERE l.reader_id = p_reader_id
          AND (f.paid_amount < f.amount OR
               10 * (COALESCE(l.return_date, CURRENT_DATE) - l.due_date) > COALESCE(f.paid_amount, 0))
    ) THEN
        RETURN 'Unpaid fine';
    END IF;

    SELECT reader_id INTO v_first_reader
    FROM city_library.reservations
    WHERE book_id = p_book_id AND status = 'в очереди'
    ORDER BY reserved_at, id LIMIT 1;
    IF FOUND AND v_first_reader <> p_reader_id THEN
        RETURN 'Another reader is first in the queue';
    END IF;
    IF EXISTS (
        SELECT 1 FROM city_library.loans
        WHERE reader_id = p_reader_id AND book_id = p_book_id AND return_date IS NULL
    ) THEN
        RETURN 'The reader already has this book';
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.check_issue(
    p_reader_id INTEGER, p_book_id INTEGER, p_subscription_id INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '%', COALESCE(
        city_library.issue_reason(p_reader_id, p_book_id, p_subscription_id), 'можно выдать'
    );
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.refresh_blocks()
LANGUAGE plpgsql AS $$
BEGIN
    WITH blocked_ids AS (
        SELECT sr.subscription_id
        FROM city_library.fines f
        JOIN city_library.loans l ON l.id = f.loan_id
        JOIN city_library.subscription_readers sr ON sr.reader_id = l.reader_id
        WHERE f.amount > 500 AND f.paid_amount < f.amount
    )
    UPDATE city_library.subscriptions
    SET blocked = id IN (SELECT subscription_id FROM blocked_ids)
    WHERE blocked <> (id IN (SELECT subscription_id FROM blocked_ids));
END;
$$;

-- NULL selects all loans for the daily run.
CREATE OR REPLACE PROCEDURE city_library.charge_fines(p_loan_id INTEGER)
LANGUAGE plpgsql AS $$
DECLARE
    r RECORD;
    extra NUMERIC(10, 2);
    changed INTEGER := 0;
BEGIN
    FOR r IN
        SELECT l.id, l.reader_id, f.loan_id, COALESCE(l.return_date, CURRENT_DATE) AS stop_date,
               COALESCE(f.charged_until, l.due_date) AS last_date
        FROM city_library.loans l
        LEFT JOIN city_library.fines f ON f.loan_id = l.id
        WHERE (p_loan_id IS NULL OR l.id = p_loan_id)
          AND COALESCE(l.return_date, CURRENT_DATE) > COALESCE(f.charged_until, l.due_date)
        ORDER BY l.id
    LOOP
        extra := 10 * (r.stop_date - r.last_date);
        IF r.loan_id IS NULL THEN
            INSERT INTO city_library.fines(loan_id, amount, charged_until)
            VALUES (r.id, extra, r.stop_date);
        ELSE
            UPDATE city_library.fines
            SET amount = amount + extra, charged_until = r.stop_date
            WHERE loan_id = r.id;
        END IF;
        changed := changed + 1;
        RAISE NOTICE 'Loan %, reader %: added RUB %', r.id, r.reader_id, extra;
    END LOOP;
    IF changed > 0 OR p_loan_id IS NULL THEN
        CALL city_library.refresh_blocks();
    END IF;
    IF p_loan_id IS NULL THEN
        RAISE NOTICE 'Fines updated: %', changed;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.accrue_fines()
LANGUAGE plpgsql AS $$
BEGIN
    CALL city_library.charge_fines(NULL);
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.issue_book(
    p_reader_id INTEGER, p_book_id INTEGER, p_subscription_id INTEGER, p_due_date DATE
)
LANGUAGE plpgsql AS $$
DECLARE
    v_id INTEGER;
BEGIN
    -- The loan trigger checks both direct inserts and procedure calls.
    INSERT INTO city_library.loans(reader_id, book_id, subscription_id, issue_date, due_date)
    VALUES (p_reader_id, p_book_id, p_subscription_id, CURRENT_DATE, p_due_date)
    RETURNING id INTO v_id;
    RAISE NOTICE 'Loan % created', v_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.return_book(p_loan_id INTEGER)
LANGUAGE plpgsql AS $$
DECLARE
    v_due DATE;
BEGIN
    UPDATE city_library.loans SET return_date = CURRENT_DATE
    WHERE id = p_loan_id AND return_date IS NULL
    RETURNING due_date INTO v_due;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No open loan with id %', p_loan_id;
    END IF;
    IF v_due < CURRENT_DATE THEN
        CALL city_library.charge_fines(p_loan_id);
    END IF;
    RAISE NOTICE 'Loan % closed', p_loan_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.pay_fine(p_loan_id INTEGER, p_amount NUMERIC)
LANGUAGE plpgsql AS $$
DECLARE
    v_debt NUMERIC(10, 2);
BEGIN
    CALL city_library.charge_fines(p_loan_id);
    SELECT amount - paid_amount INTO v_debt FROM city_library.fines WHERE loan_id = p_loan_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No fine for loan %', p_loan_id;
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 OR p_amount > v_debt
       OR p_amount <> ROUND(p_amount, 2) THEN
        RAISE EXCEPTION 'Enter a positive amount up to RUB % with at most two decimal places', v_debt;
    END IF;
    UPDATE city_library.fines SET paid_amount = paid_amount + p_amount WHERE loan_id = p_loan_id;
    CALL city_library.refresh_blocks();
    RAISE NOTICE 'Paid RUB % for loan %', p_amount, p_loan_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.reserve_book(p_reader_id INTEGER, p_book_id INTEGER)
LANGUAGE plpgsql AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO city_library.reservations(book_id, reader_id)
    VALUES (p_book_id, p_reader_id) RETURNING id INTO v_id;
    RAISE NOTICE 'Reservation % created', v_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.cancel_reservation(p_reservation_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE city_library.reservations SET status = 'отменена'
    WHERE id = p_reservation_id AND status = 'в очереди';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active reservation % not found', p_reservation_id;
    END IF;
    RAISE NOTICE 'Reservation % cancelled', p_reservation_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.register_event(p_reader_id INTEGER, p_event_id INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO city_library.event_readers(event_id, reader_id)
    VALUES (p_event_id, p_reader_id);
    RAISE NOTICE 'Reader % registered for event %', p_reader_id, p_event_id;
END;
$$;

CREATE OR REPLACE PROCEDURE city_library.return_reader_book(p_reader_id INTEGER, p_book_id INTEGER)
LANGUAGE plpgsql AS $$
DECLARE
    v_loan_id INTEGER;
BEGIN
    SELECT id INTO v_loan_id FROM city_library.loans
    WHERE reader_id = p_reader_id AND book_id = p_book_id AND return_date IS NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No open loan for this reader and book';
    END IF;
    CALL city_library.return_book(v_loan_id);
END;
$$;
