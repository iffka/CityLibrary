---
layout: center
css: unocss
title: Городская библиотека
info: Защита проекта по базам данных
colorSchema: dark
transition: fade-out
routerMode: hash
highlighter: shiki
lineNumbers: false
drawings:
  persist: false
preload: false
glowSeed: 228
fonts:
  sans: Segoe UI
  serif: Oranienbaum, Georgia
  mono: Consolas
  local: Segoe UI, Oranienbaum, Georgia, Consolas
---

<div relative grid place-items-center min-h-64>
  <h1
    absolute whitespace-nowrap m-0! text-5xl!
    transition duration-500 ease-in-out
    :class="$clicks < 1 ? 'translate-y-0 scale-100 text-white' : 'translate-y--22 scale-50 text-white/40'"
  >
    Городская библиотека
  </h1>

  <div v-click="1" text-center pt-12>
    <div text-xs>CITYLIBRARY / POSTGRESQL</div>
    <p>Проджект по базам данных</p>
    <div grid grid-cols-2 gap-12 mt-6>
      <div><strong text-2xl>Тимофеев Дмитрий</strong><br></div>
      <div><strong text-2xl>Болохов Кирилл</strong><br></div>
    </div>
  </div>
</div>

---
class: py-10
---

# Что хранит и учитывает база

<div grid grid-cols-3 gap-6 mt-8>
  <section class="framed-card">
    <h2>Каталог</h2>
    <p>Книги, журналы и электронные ресурсы.</p>
    <p>Для книг храним жанр, авторов, издательство и число экземпляров.</p>
  </section>
  <section v-click class="framed-card">
    <h2>Абонементы</h2>
    <p>Месячные, годовые и семейные.</p>
    <p>Читатели берут и возвращают книги, занимают очередь и оплачивают штрафы.</p>
  </section>
  <section v-click class="framed-card">
    <h2>Мероприятия</h2>
    <p>Встречи с авторами, лекции и выставки.</p>
    <p>Для записи проверяем число мест. После события отмечаем посещение.</p>
  </section>
</div>


---
class: py-10
---

# Как выдача связывает данные

<div grid grid-cols-2 gap-8 mt-6>
  <div text-center aria-label="Один читатель, одна книга и один абонемент могут относиться к нескольким выдачам. С каждой выдачей связан ноль или один штраф.">
    <div grid grid-cols-3 gap-2>
      <div><strong>Читатель</strong><br><code>readers</code></div>
      <div><strong>Книга</strong><br><code>books</code></div>
      <div><strong>Абонемент</strong><br><code>subscriptions</code></div>
    </div>
    <div grid grid-cols-3 gap-2 my-3 aria-hidden="true"><span>↓ 1:N</span><span>↓ 1:N</span><span>↓ 1:N</span></div>
    <div><strong>Выдача</strong><br><code>loans</code></div>
    <div my-3 aria-hidden="true">↓ 1 : 0..1</div>
    <div><strong>Штраф</strong><br><code>fines</code></div>
  </div>

  <div>
    <div>
      <h2>Книги и авторы</h2>
      <p>Связь многие ко многим через <code>book_authors</code>.</p>
    </div>
    <div>
      <h2>Абонементы и читатели</h2>
      <p><code>subscription_readers</code> позволяет привязать нескольких читателей к семейному абонементу.</p>
    </div>
    <Link to="13">Полная ER-диаграмма ↗</Link>
  </div>
</div>



---
class: py-10
---

# Запросы и представления

<div grid grid-cols-2 gap-6 mt-6>
  <section class="framed-card">
    <h2>Четыре запроса</h2>
    <ul>
      <li>Книги с просрочкой больше 30 дней</li>
      <li>Топ-10 авторов по числу выдач</li>
      <li>Популярные жанры у читателей до 18 лет</li>
      <li>Читатели с более чем тремя активными абонементами</li>
    </ul>
  </section>

</div>

---
class: py-10 query-slide
---

# Книги с просрочкой больше 30 дней

```sql
SELECT b.title AS book, r.full_name AS reader,
       CURRENT_DATE - l.due_date AS overdue_days
FROM city_library.loans l
JOIN city_library.books b ON b.id = l.book_id
JOIN city_library.readers r ON r.id = l.reader_id
WHERE l.return_date IS NULL
  AND l.due_date < CURRENT_DATE - 30
ORDER BY overdue_days DESC, l.id;
```


---
class: py-10 query-slide
---

# Топ-10 авторов по числу выдач

```sql
SELECT a.id AS author_id, a.full_name AS author,
       COUNT(l.id) AS loans_count
FROM city_library.authors a
JOIN city_library.book_authors ba ON ba.author_id = a.id
JOIN city_library.loans l ON l.book_id = ba.book_id
GROUP BY a.id, a.full_name
ORDER BY loans_count DESC, a.id
LIMIT 10;
```


---
class: py-10 query-slide
---

# Популярные жанры у читателей до 18 лет

```sql
SELECT g.name AS genre, COUNT(*) AS loans_count
FROM city_library.loans l
JOIN city_library.books b ON b.id = l.book_id
JOIN city_library.genres g ON g.id = b.genre_id
JOIN city_library.readers r ON r.id = l.reader_id
WHERE EXTRACT(YEAR FROM AGE(CURRENT_DATE, r.birth_date)) < 18
GROUP BY g.id, g.name
ORDER BY loans_count DESC, g.id;
```


---
class: py-10 query-slide
---

# Читатели с более чем тремя активными абонементами

```sql
SELECT full_name, active_subscriptions
FROM city_library.v_reader_subscriptions
WHERE active_subscriptions > 3
ORDER BY active_subscriptions DESC, id;
```


---
class: py-10
---

# Как работает «идеальная полка»

Порядок секций и книг зависит от выдач за последний год.

<div grid grid-cols-2 gap-6 mt-6>
  <div class="framed-card">
    <ol>
      <li><strong>Ранжируем жанры.</strong> Популярные жанры получают первые секции.</li>
      <li><strong>Ранжируем книги.</strong> В каждой секции чаще выдаваемые книги стоят первыми.</li>
      <li><strong>Назначаем место.</strong> На каждой полке размещаем до 10 позиций.</li>
    </ol>
  </div>
  <div v-click class="framed-card">
    <code>v_ideal_shelf</code>
    <div grid grid-cols-3 gap-3 mt-4>
      <div><strong text-3xl>1</strong><br>секция</div>
      <div><strong text-3xl>1</strong><br>полка</div>
      <div><strong text-3xl>1</strong><br>место</div>
    </div>
    <p>В тестовой базе у первой секции 168 выдач за год. На книгу на первой позиции приходится 26.</p>
  </div>
</div>



---
class: py-10
---

# Проверка выдачи и начисление штрафов

<div grid grid-cols-2 gap-6 mt-6>
  <section class="framed-card">
    <code>check_issue</code>
    <h2>Можно ли выдать книгу?</h2>
    <ul>
      <li>Есть свободный экземпляр</li>
      <li>Абонемент действует и лимит позволяет выдачу</li>
      <li>У читателя нет непогашенного штрафа</li>
      <li>Выдача соблюдает очередь бронирования</li>
    </ul>
  </section>
  <section v-click class="framed-card">
    <code>accrue_fines</code>
    <h2>Сколько начислить за просрочку?</h2>
    <p><strong text-3xl>10 ₽</strong> за день просрочки</p>
    <p>Неоплаченный штраф свыше 500 ₽ блокирует абонемент до полной оплаты.</p>
  </section>
</div>



---
class: py-10
---

# Демонстрация в PostgreSQL

<div class="demo-grid">
  <div class="demo-context">
    <section>
      <h2>Выдача и возврат</h2>
      <p>Смена статуса и отказ при исчерпанном лимите.</p>
    </section>
    <section>
      <h2>Очередь бронирования</h2>
      <p>Освободившийся экземпляр получает первый читатель в очереди.</p>
    </section>
    <section>
      <h2>Штраф и оплата</h2>
      <p>Порог 500 ₽, блокировка при 510 ₽ и снятие блокировки после оплаты.</p>
    </section>
    <section>
      <h2>Запись на мероприятие</h2>
      <p>Регистрация на последнее свободное место.</p>
    </section>
  </div>
  <section class="demo-sql">
    <h2>Выдача и возврат в одной транзакции</h2>

```sql
BEGIN;
SET LOCAL search_path TO city_library, public;
CALL check_issue(1, 10, 1);
CALL issue_book(1, 10, 1, CURRENT_DATE + 7);
SELECT status FROM v_loan_status
WHERE reader_id = 1 AND book_id = 10;
CALL return_reader_book(1, 10);
SELECT status FROM v_loan_status
WHERE reader_id = 1 AND book_id = 10;
ROLLBACK;
```

  </section>
</div>

Сценарии в `sql/07_demo.sql`



---
class: py-10
---

<script setup>
const diagramUrl = import.meta.env.BASE_URL + 'citylibrary-er.png'
</script>

<div flex items-center justify-between gap-4>
  <h1>Полная ER-диаграмма</h1>
  <Link to="3">К модели данных</Link>
</div>

<a :href="diagramUrl" target="_blank" rel="noopener" aria-label="Открыть ER-диаграмму CityLibrary в полном размере">
  <img :src="diagramUrl" max-h-96 mx-auto object-contain alt="ER-диаграмма CityLibrary со связями и условными обозначениями">
</a>
