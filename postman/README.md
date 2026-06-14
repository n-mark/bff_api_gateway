# Postman tests

End-to-end сценарий по ТЗ:

1. регистрация user1
2. GET и PUT `/profile` без логина → 401
3. вход user1
4. изменение профиля user1 (PUT)
5. проверка, что профиль поменялся (GET)
6. «logout» — отбрасываем токен на клиенте (JWT stateless), доп. проверка 401
7. регистрация user2
8. вход user2
9. проверка, что user2 **не имеет доступа** к профилю user1 (ни на чтение, ни на редактирование)

## Файлы

- `arch-homework.postman_collection.json` — коллекция.
- `arch-homework.postman_environment.json` — environment с `baseUrl=http://arch.homework`.

## Запуск из Postman

1. Import → выбрать оба файла.
2. Выбрать environment `arch-homework`.
3. Run collection.

## Запуск из CLI (newman)

```bash
# установка (один раз)
npm i -g newman

# прогон с подробным выводом request/response
newman run postman/arch-homework.postman_collection.json \
  -e postman/arch-homework.postman_environment.json \
  --reporters cli \
  --reporter-cli-show-timestamps \
  --verbose
```

Каждый тест дополнительно печатает в консоль метод, URL, заголовки, тело запроса и тело ответа (см. `event.test` в коллекции), поэтому даже без `--verbose` в stdout будет видно «что отправили / что получили».

## Случайные данные

Все логины, пароли, email, phone, имена, города и bio генерируются один раз в начале прогона из faker-переменных Postman (`{{$randomUserName}}`, `{{$randomEmail}}` и т.д.) и сохраняются в collection variables `u1_*` / `u2_*`. Повторный прогон коллекции — новые пользователи.

## Замечания по проверкам user2 → user1

В нашем API id профиля никогда не передаётся клиентом, владелец берётся из заголовка `X-User-Id`, который выставляет Traefik после ForwardAuth-проверки JWT. Поэтому «попытка прочитать чужой профиль» проверяется так:

- user2 делает `GET /profile`. Допустимы только два исхода:
  - `404` (профиль user2 ещё не создан) — фактический отказ в доступе к user1,
  - `200` со **своим** профилем; ассерт явно проверяет, что в ответе нет значений, которые ставил user1 (`name`, `surname`, `city`, `bio`).
- user2 делает `PUT /profile` — обновляет **свой** профиль. После этого выполняется ре-логин user1 и `GET /profile` — ассерт убеждается, что профиль user1 не изменился.

Если профили хранятся с уникальным ключом `userid`, эти проверки также гарантируют, что upsert user2 не задел запись user1.
