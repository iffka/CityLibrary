SET search_path TO city_library, public;

-- 1. Overdue by more than 30 days
SELECT b.title AS book, r.full_name AS reader,
       CURRENT_DATE - l.due_date AS overdue_days
FROM loans l
JOIN books b ON b.id = l.book_id
JOIN readers r ON r.id = l.reader_id
WHERE l.return_date IS NULL AND l.due_date < CURRENT_DATE - 30
ORDER BY overdue_days DESC, l.id;

-- 2. Top ten authors, including co-authors
SELECT a.id AS author_id, a.full_name AS author, COUNT(l.id) AS loans_count
FROM authors a
JOIN book_authors ba ON ba.author_id = a.id
JOIN loans l ON l.book_id = ba.book_id
GROUP BY a.id, a.full_name
ORDER BY loans_count DESC, a.id
LIMIT 10;

-- 3. Genre popularity among readers under 18
SELECT g.name AS genre, COUNT(*) AS loans_count
FROM loans l
JOIN books b ON b.id = l.book_id
JOIN genres g ON g.id = b.genre_id
JOIN readers r ON r.id = l.reader_id
WHERE EXTRACT(YEAR FROM AGE(CURRENT_DATE, r.birth_date)) < 18
GROUP BY g.id, g.name
ORDER BY loans_count DESC, g.id;

-- 4. Readers with more than three active subscriptions
SELECT full_name, active_subscriptions
FROM v_reader_subscriptions
WHERE active_subscriptions > 3
ORDER BY active_subscriptions DESC, id;
