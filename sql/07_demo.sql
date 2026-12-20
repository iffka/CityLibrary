-- Views
BEGIN;
SET LOCAL search_path TO city_library, public;

SELECT * FROM v_book_popularity ORDER BY genre_id, place;
SELECT * FROM v_reader_activity ORDER BY books_count DESC, events_count DESC, reader_id;
SELECT * FROM v_ideal_shelf ORDER BY section_no, shelf_no, place_no;

SELECT * FROM v_available_books WHERE id IN (1, 2, 10);
SELECT * FROM v_author_books ORDER BY id LIMIT 10;
SELECT * FROM v_reader_subscriptions WHERE active_subscriptions > 3 ORDER BY id;
SELECT * FROM v_loan_status WHERE return_date IS NULL ORDER BY id;
SELECT * FROM v_reservation_queue WHERE book_id = 2 ORDER BY queue_number;
ROLLBACK;

-- Issue and return
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL check_issue(1, 10, 1);
CALL issue_book(1, 10, 1, CURRENT_DATE + 7);
SELECT * FROM v_loan_status WHERE reader_id = 1 AND book_id = 10;
CALL return_reader_book(1, 10);
SELECT * FROM v_loan_status WHERE reader_id = 1 AND book_id = 10;
ROLLBACK;

-- Fines at RUB 500 and 510
BEGIN;
SET LOCAL search_path TO city_library, public;
SELECT l.id, r.full_name, f.amount, f.paid_amount, s.blocked
FROM fines f
JOIN loans l ON l.id = f.loan_id
JOIN readers r ON r.id = l.reader_id
JOIN subscriptions s ON s.id = l.subscription_id
WHERE l.id IN (1905, 1906);
CALL check_issue(184, 10, 184);
CALL check_issue(186, 10, 186);
CALL pay_fine(1906, 10);
SELECT amount, paid_amount FROM fines WHERE loan_id = 1906;
SELECT blocked FROM subscriptions WHERE id = 186;
CALL pay_fine(1906, 500);
SELECT blocked FROM subscriptions WHERE id = 186;
CALL check_issue(186, 10, 186);
CALL accrue_fines();
SELECT amount, paid_amount FROM fines WHERE loan_id = 1906;
ROLLBACK;

-- Reservation priority
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL check_issue(1, 2, 1);
CALL return_book(1903);
CALL check_issue(2, 2, 2);
CALL check_issue(1, 2, 1);
CALL issue_book(1, 2, 1, CURRENT_DATE + 7);
SELECT id, reader_id, status FROM reservations WHERE id = 1;
SELECT * FROM v_reservation_queue WHERE book_id = 2 ORDER BY queue_number;
ROLLBACK;

-- Monthly limit
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL issue_book(1, 20, 261, CURRENT_DATE + 7);
CALL issue_book(1, 21, 261, CURRENT_DATE + 7);
CALL issue_book(1, 22, 261, CURRENT_DATE + 7);
CALL issue_book(1, 23, 261, CURRENT_DATE + 7);
CALL issue_book(1, 24, 261, CURRENT_DATE + 7);
CALL check_issue(1, 25, 261);
ROLLBACK;

-- New reservation
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL cancel_reservation(1);
CALL reserve_book(90, 2);
SELECT * FROM v_reservation_queue WHERE book_id = 2 ORDER BY queue_number;
ROLLBACK;

-- Last seat
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL register_event(1, 100);
SELECT * FROM event_readers WHERE event_id = 100;
ROLLBACK;
