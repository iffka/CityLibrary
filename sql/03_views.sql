SET search_path TO city_library, public;

CREATE OR REPLACE VIEW v_loan_status AS
SELECT l.id, l.reader_id, l.book_id, l.subscription_id,
       l.issue_date, l.due_date, l.return_date,
       CASE
           WHEN l.return_date IS NOT NULL THEN 'возвращена'
           WHEN l.due_date < CURRENT_DATE THEN 'просрочена'
           ELSE 'выдана'
       END AS status
FROM loans l;

CREATE OR REPLACE VIEW v_author_books AS
SELECT a.id, a.full_name, a.biography, a.country,
       COUNT(ba.book_id) AS books_count
FROM authors a
LEFT JOIN book_authors ba ON ba.author_id = a.id
GROUP BY a.id, a.full_name, a.biography, a.country;

CREATE OR REPLACE VIEW v_reader_subscriptions AS
SELECT r.id, r.full_name, r.birth_date, r.address, r.phone, r.registered,
       COUNT(s.id) AS active_subscriptions
FROM readers r
LEFT JOIN subscription_readers sr ON sr.reader_id = r.id
LEFT JOIN subscriptions s ON s.id = sr.subscription_id
    AND CURRENT_DATE BETWEEN s.start_date AND s.end_date
    AND NOT s.blocked
GROUP BY r.id, r.full_name, r.birth_date, r.address, r.phone, r.registered;

CREATE OR REPLACE VIEW v_reservation_queue AS
SELECT r.id, r.book_id, r.reader_id, r.reserved_at,
       ROW_NUMBER() OVER (
           PARTITION BY r.book_id ORDER BY r.reserved_at, r.id
       ) AS queue_number
FROM reservations r
WHERE r.status = 'в очереди';

CREATE OR REPLACE VIEW v_available_books AS
SELECT b.id, b.title, b.copies_count - COALESCE(l.busy, 0) AS available
FROM books b
LEFT JOIN (
    SELECT book_id, COUNT(*) AS busy
    FROM loans
    WHERE return_date IS NULL
    GROUP BY book_id
) l ON l.book_id = b.id;

CREATE OR REPLACE VIEW v_book_rank AS
SELECT b.id AS book_id, b.title, b.genre_id, COUNT(l.id) AS loans_count,
       ROW_NUMBER() OVER (
           PARTITION BY b.genre_id ORDER BY COUNT(l.id) DESC, b.id
       ) AS place
FROM books b
LEFT JOIN loans l ON l.book_id = b.id
    AND l.issue_date BETWEEN (CURRENT_DATE - INTERVAL '1 year')::date AND CURRENT_DATE
GROUP BY b.id, b.title, b.genre_id;

CREATE OR REPLACE VIEW v_book_popularity AS
SELECT b.genre_id, g.name AS genre, b.place, b.book_id, b.title, b.loans_count
FROM v_book_rank b
JOIN genres g ON g.id = b.genre_id
WHERE b.place <= 5;

CREATE OR REPLACE VIEW v_reader_activity AS
WITH loan_counts AS (
    SELECT reader_id, COUNT(*) AS books_count
    FROM loans
    WHERE issue_date >= (CURRENT_DATE - INTERVAL '1 month')::date
      AND issue_date <= CURRENT_DATE
    GROUP BY reader_id
), event_counts AS (
    SELECT er.reader_id, COUNT(*) AS events_count
    FROM event_readers er
    JOIN events e ON e.id = er.event_id
    WHERE er.attended
      AND e.event_time >= CURRENT_TIMESTAMP - INTERVAL '1 month'
      AND e.event_time <= CURRENT_TIMESTAMP
    GROUP BY er.reader_id
)
SELECT r.id AS reader_id, r.full_name,
       COALESCE(lc.books_count, 0) AS books_count,
       COALESCE(ec.events_count, 0) AS events_count
FROM readers r
LEFT JOIN loan_counts lc ON lc.reader_id = r.id
LEFT JOIN event_counts ec ON ec.reader_id = r.id;

CREATE OR REPLACE VIEW v_ideal_shelf AS
WITH demand AS (
    SELECT genre_id, SUM(loans_count) AS genre_loans
    FROM v_book_rank
    GROUP BY genre_id
), sections AS (
    SELECT genre_id, genre_loans,
           ROW_NUMBER() OVER (ORDER BY genre_loans DESC, genre_id) AS section_no,
           SUM(genre_loans) OVER () AS total
    FROM demand
)
SELECT b.book_id, b.title, g.name AS genre, s.section_no,
       (b.place - 1) / 10 + 1 AS shelf_no,
       (b.place - 1) % 10 + 1 AS place_no,
       b.place AS book_position, b.loans_count, s.genre_loans,
       CASE WHEN s.total = 0 THEN 0
            ELSE ROUND(100.0 * s.genre_loans / s.total, 2) END AS preference_pct
FROM v_book_rank b
JOIN sections s ON s.genre_id = b.genre_id
JOIN genres g ON g.id = b.genre_id;
