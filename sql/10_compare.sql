-- Run in one session. ROLLBACK removes both test tables.
SET search_path TO city_library, public;
BEGIN;

CREATE TABLE loans_before (
    id INTEGER PRIMARY KEY,
    reader_id INTEGER NOT NULL,
    book_id INTEGER NOT NULL,
    subscription_id INTEGER NOT NULL,
    issue_date DATE NOT NULL,
    due_date DATE NOT NULL,
    return_date DATE
);
INSERT INTO loans_before SELECT * FROM loans;
CREATE INDEX before_loans_book_idx ON loans_before(book_id, return_date);
CREATE INDEX before_loans_subscription_idx ON loans_before(subscription_id, return_date);
CREATE INDEX before_loans_reader_idx ON loans_before(reader_id, issue_date);
CREATE INDEX before_loans_date_idx ON loans_before(issue_date, book_id);
ANALYZE loans_before;

CREATE TABLE loans_after (
    id INTEGER PRIMARY KEY,
    reader_id INTEGER NOT NULL,
    book_id INTEGER NOT NULL,
    subscription_id INTEGER NOT NULL,
    issue_date DATE NOT NULL,
    due_date DATE NOT NULL,
    return_date DATE
);
INSERT INTO loans_after SELECT * FROM loans;
CREATE INDEX after_open_book_idx ON loans_after(book_id) WHERE return_date IS NULL;
CREATE INDEX after_open_subscription_idx ON loans_after(subscription_id) WHERE return_date IS NULL;
CREATE INDEX after_open_reader_idx ON loans_after(reader_id) WHERE return_date IS NULL;
CREATE INDEX after_loans_reader_idx ON loans_after(reader_id, issue_date);
CREATE INDEX after_loans_date_idx ON loans_after(issue_date, book_id);
ANALYZE loans_after;
ANALYZE books;
ANALYZE readers;

-- 1. Available copies in the catalogue
EXPLAIN ANALYZE
SELECT b.id, b.title, b.copies_count - COALESCE(l.busy, 0) AS available
FROM books b
LEFT JOIN (
    SELECT book_id, COUNT(*) AS busy
    FROM loans_before
    WHERE return_date IS NULL
    GROUP BY book_id
) l ON l.book_id = b.id;

EXPLAIN ANALYZE
SELECT b.id, b.title, b.copies_count - COALESCE(l.busy, 0) AS available
FROM books b
LEFT JOIN (
    SELECT book_id, COUNT(*) AS busy
    FROM loans_after
    WHERE return_date IS NULL
    GROUP BY book_id
) l ON l.book_id = b.id;

-- 2. Books on loan to reader 41
EXPLAIN ANALYZE
SELECT book_id, due_date FROM loans_before
WHERE reader_id = 41 AND return_date IS NULL;

EXPLAIN ANALYZE
SELECT book_id, due_date FROM loans_after
WHERE reader_id = 41 AND return_date IS NULL;

-- 3. Loans on subscription 41
EXPLAIN ANALYZE
SELECT COUNT(*) FROM loans_before
WHERE subscription_id = 41 AND return_date IS NULL;

EXPLAIN ANALYZE
SELECT COUNT(*) FROM loans_after
WHERE subscription_id = 41 AND return_date IS NULL;

-- 4. Overdue by more than 30 days
EXPLAIN ANALYZE
SELECT b.title AS book, r.full_name AS reader,
       CURRENT_DATE - l.due_date AS overdue_days
FROM loans_before l
JOIN books b ON b.id = l.book_id
JOIN readers r ON r.id = l.reader_id
WHERE l.return_date IS NULL AND l.due_date < CURRENT_DATE - 30
ORDER BY overdue_days DESC, l.id;

EXPLAIN ANALYZE
SELECT b.title AS book, r.full_name AS reader,
       CURRENT_DATE - l.due_date AS overdue_days
FROM loans_after l
JOIN books b ON b.id = l.book_id
JOIN readers r ON r.id = l.reader_id
WHERE l.return_date IS NULL AND l.due_date < CURRENT_DATE - 30
ORDER BY overdue_days DESC, l.id;

ROLLBACK;
