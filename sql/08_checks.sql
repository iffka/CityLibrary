SET search_path TO city_library, public;

WITH row_counts AS (
    SELECT COUNT(*) AS rows_count FROM authors UNION ALL
    SELECT COUNT(*) FROM book_authors UNION ALL
    SELECT COUNT(*) FROM books UNION ALL
    SELECT COUNT(*) FROM electronic_resources UNION ALL
    SELECT COUNT(*) FROM event_readers UNION ALL
    SELECT COUNT(*) FROM events UNION ALL
    SELECT COUNT(*) FROM fines UNION ALL
    SELECT COUNT(*) FROM genres UNION ALL
    SELECT COUNT(*) FROM journals UNION ALL
    SELECT COUNT(*) FROM loans UNION ALL
    SELECT COUNT(*) FROM publishers UNION ALL
    SELECT COUNT(*) FROM readers UNION ALL
    SELECT COUNT(*) FROM reservations UNION ALL
    SELECT COUNT(*) FROM subscription_readers UNION ALL
    SELECT COUNT(*) FROM subscription_types UNION ALL
    SELECT COUNT(*) FROM subscriptions
)
SELECT COUNT(*) AS tables_count, SUM(rows_count) AS total_rows,
       ROUND(AVG(rows_count), 2) AS average_rows FROM row_counts;

-- All counts should be zero after installation.
SELECT 'Books without authors' AS problem, COUNT(*) AS errors
FROM books b
WHERE NOT EXISTS (SELECT 1 FROM book_authors a WHERE a.book_id = b.id)
UNION ALL
SELECT 'Negative stock', COUNT(*) FROM v_available_books WHERE available < 0
UNION ALL
SELECT 'Exceeded subscription limit', COUNT(*)
FROM subscriptions s JOIN subscription_types t ON t.id = s.type_id
WHERE t.book_limit < (
    SELECT COUNT(*) FROM loans WHERE subscription_id = s.id AND return_date IS NULL
)
UNION ALL
SELECT 'Loan outside subscription dates', COUNT(*)
FROM loans l JOIN subscriptions s ON s.id = l.subscription_id
WHERE l.issue_date < s.start_date OR l.due_date > s.end_date
UNION ALL
SELECT 'Missing or incorrect fine', COUNT(*)
FROM loans l LEFT JOIN fines f ON f.loan_id = l.id
WHERE COALESCE(f.amount, 0) <> CASE
    WHEN COALESCE(l.return_date, CURRENT_DATE) > l.due_date
    THEN 10 * (COALESCE(l.return_date, CURRENT_DATE) - l.due_date) ELSE 0 END
UNION ALL
SELECT 'Overbooked event', COUNT(*)
FROM events e
WHERE e.max_readers < (SELECT COUNT(*) FROM event_readers WHERE event_id = e.id)
UNION ALL
SELECT 'Missing activity', COUNT(*) FROM readers
WHERE id NOT IN (SELECT reader_id FROM v_reader_activity)
UNION ALL
SELECT 'Unplaced book', COUNT(*) FROM books
WHERE id NOT IN (SELECT book_id FROM v_ideal_shelf)
UNION ALL
SELECT 'Duplicate shelf position', COUNT(*) FROM (
    SELECT section_no, shelf_no, place_no FROM v_ideal_shelf
    GROUP BY section_no, shelf_no, place_no HAVING COUNT(*) > 1
) duplicates;

-- Check stock and subscription limits at the end of each day.
WITH movements AS (
    SELECT book_id, subscription_id, issue_date AS dt, 1 AS delta FROM loans
    UNION ALL
    SELECT book_id, subscription_id, return_date, -1 FROM loans WHERE return_date IS NOT NULL
), balances AS (
    SELECT book_id, subscription_id, dt,
           SUM(delta) OVER (PARTITION BY book_id ORDER BY dt) AS busy,
           SUM(delta) OVER (PARTITION BY subscription_id ORDER BY dt) AS borrowed
    FROM movements
)
SELECT COUNT(*) AS history_errors
FROM balances x
JOIN books b ON b.id = x.book_id
JOIN subscriptions s ON s.id = x.subscription_id
JOIN subscription_types t ON t.id = s.type_id
WHERE x.busy > b.copies_count OR x.borrowed > t.book_limit;
