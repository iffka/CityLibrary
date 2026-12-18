-- Replaces the city_library schema and its data.
BEGIN;
DROP SCHEMA IF EXISTS city_library CASCADE;
CREATE SCHEMA city_library;
SET search_path TO city_library, public;

CREATE TABLE authors (
    id SERIAL PRIMARY KEY,
    full_name VARCHAR(150) NOT NULL,
    biography TEXT NOT NULL,
    country VARCHAR(80) NOT NULL
);

CREATE TABLE genres (
    id SERIAL PRIMARY KEY,
    name VARCHAR(80) NOT NULL UNIQUE
);

CREATE TABLE publishers (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE books (
    id SERIAL PRIMARY KEY,
    isbn CHAR(13) NOT NULL UNIQUE CHECK (isbn ~ '^[0-9]{13}$'),
    title VARCHAR(200) NOT NULL,
    genre_id INTEGER NOT NULL REFERENCES genres(id),
    publication_year INTEGER NOT NULL CHECK (publication_year BETWEEN 1450 AND 2100),
    publisher_id INTEGER NOT NULL REFERENCES publishers(id),
    copies_count INTEGER NOT NULL CHECK (copies_count > 0)
);

CREATE TABLE book_authors (
    book_id INTEGER NOT NULL REFERENCES books(id),
    author_id INTEGER NOT NULL REFERENCES authors(id),
    PRIMARY KEY (book_id, author_id)
);

CREATE TABLE journals (
    id SERIAL PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    issn CHAR(9) NOT NULL CHECK (issn ~ '^[0-9]{4}-[0-9]{3}[0-9X]$'),
    issue_number INTEGER NOT NULL CHECK (issue_number > 0),
    issue_date DATE NOT NULL,
    publisher_id INTEGER NOT NULL REFERENCES publishers(id),
    copies_count INTEGER NOT NULL CHECK (copies_count > 0),
    UNIQUE (issn, issue_number, issue_date)
);

CREATE TABLE electronic_resources (
    id SERIAL PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    resource_type VARCHAR(30) NOT NULL
        CHECK (resource_type IN ('электронная книга', 'аудиокнига', 'справочник')),
    resource_url VARCHAR(300) NOT NULL UNIQUE,
    access_note VARCHAR(200) NOT NULL
);

CREATE TABLE readers (
    id SERIAL PRIMARY KEY,
    full_name VARCHAR(150) NOT NULL,
    birth_date DATE NOT NULL,
    address VARCHAR(200) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    registered DATE NOT NULL DEFAULT CURRENT_DATE,
    CHECK (birth_date < registered)
);

CREATE TABLE subscription_types (
    id SERIAL PRIMARY KEY,
    name VARCHAR(20) NOT NULL UNIQUE
        CHECK (name IN ('месячный', 'годовой', 'семейный')),
    price NUMERIC(8, 2) NOT NULL CHECK (price >= 0),
    months_count INTEGER NOT NULL CHECK (months_count > 0),
    book_limit INTEGER NOT NULL CHECK (book_limit > 0)
);

CREATE TABLE subscriptions (
    id SERIAL PRIMARY KEY,
    type_id INTEGER NOT NULL REFERENCES subscription_types(id),
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    blocked BOOLEAN NOT NULL DEFAULT FALSE,
    CHECK (end_date >= start_date)
);

CREATE TABLE subscription_readers (
    subscription_id INTEGER NOT NULL REFERENCES subscriptions(id),
    reader_id INTEGER NOT NULL REFERENCES readers(id),
    PRIMARY KEY (subscription_id, reader_id)
);

CREATE TABLE loans (
    id SERIAL PRIMARY KEY,
    reader_id INTEGER NOT NULL REFERENCES readers(id),
    book_id INTEGER NOT NULL REFERENCES books(id),
    subscription_id INTEGER NOT NULL,
    issue_date DATE NOT NULL DEFAULT CURRENT_DATE,
    due_date DATE NOT NULL,
    return_date DATE,
    FOREIGN KEY (subscription_id, reader_id)
        REFERENCES subscription_readers(subscription_id, reader_id),
    CHECK (due_date >= issue_date),
    CHECK (return_date IS NULL OR return_date >= issue_date)
);

CREATE TABLE fines (
    loan_id INTEGER PRIMARY KEY REFERENCES loans(id),
    amount NUMERIC(10, 2) NOT NULL CHECK (amount > 0),
    paid_amount NUMERIC(10, 2) NOT NULL DEFAULT 0,
    charged_until DATE NOT NULL,
    CHECK (paid_amount >= 0 AND paid_amount <= amount)
);

CREATE TABLE reservations (
    id SERIAL PRIMARY KEY,
    book_id INTEGER NOT NULL REFERENCES books(id),
    reader_id INTEGER NOT NULL REFERENCES readers(id),
    reserved_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(20) NOT NULL DEFAULT 'в очереди'
        CHECK (status IN ('в очереди', 'выполнена', 'отменена'))
);

CREATE TABLE events (
    id SERIAL PRIMARY KEY,
    event_type VARCHAR(30) NOT NULL
        CHECK (event_type IN ('встреча с автором', 'лекция', 'выставка')),
    topic VARCHAR(200) NOT NULL,
    event_time TIMESTAMP NOT NULL,
    max_readers INTEGER NOT NULL CHECK (max_readers > 0),
    author_id INTEGER REFERENCES authors(id),
    CHECK (event_type <> 'встреча с автором' OR author_id IS NOT NULL)
);

CREATE TABLE event_readers (
    event_id INTEGER NOT NULL REFERENCES events(id),
    reader_id INTEGER NOT NULL REFERENCES readers(id),
    attended BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (event_id, reader_id)
);

CREATE INDEX open_book_idx ON loans(book_id) WHERE return_date IS NULL;
CREATE INDEX open_subscription_idx ON loans(subscription_id) WHERE return_date IS NULL;
CREATE INDEX open_reader_idx ON loans(reader_id) WHERE return_date IS NULL;
CREATE INDEX loans_reader_idx ON loans(reader_id, issue_date);
CREATE INDEX loans_date_idx ON loans(issue_date, book_id);
CREATE INDEX book_authors_author_idx ON book_authors(author_id, book_id);
CREATE INDEX reservations_queue_idx ON reservations(book_id, status, reserved_at, id);
CREATE UNIQUE INDEX reservations_active_idx ON reservations(book_id, reader_id)
    WHERE status = 'в очереди';
CREATE INDEX events_date_idx ON events(event_time);
COMMIT;
