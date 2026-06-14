# Архитектурное решение

## Компоненты

| Компонент | Назначение | Стек |
|---|---|---|
| **Traefik** (уже в кластере) | API Gateway: маршрутизация по Host/Path, ForwardAuth | Traefik v2/v3 CRDs |
| **auth-service** | Регистрация, логин (JWT), валидация токена для ForwardAuth | Go, `net/http`, `golang-jwt/v5`, Postgres (`usersdb`) |
| **profile-service** | CRUD профиля текущего пользователя | Go, `net/http`, `pgx/v5`, Postgres (`profiledb`) |
| **Postgres** | Хранилище. Один инстанс, две логические БД | postgres:16-alpine, StatefulSet + PVC |

## Маршруты на `arch.homework`

| Path | Сервис | Защита |
|---|---|---|
| `POST /register` | auth-service | public |
| `POST /login` | auth-service | public |
| `GET  /validate` | auth-service | internal |
| `GET  /profile`, `PUT /profile` | profile-service | **Traefik ForwardAuth** через `auth-service /validate` |

## Ключевые решения

1. **API Gateway = Traefik.**
2. **Аутентификация снаружи сервиса (ForwardAuth).** Profile-service ничего не знает о JWT и устройстве токенов; он доверяет заголовку `X-User-Id`, который инжектит Traefik, получив 200 от `auth-service /validate`. Это даёт:
   - единственную точку валидации токена,
   - возможность сменить тип токена/IDP без правок profile-service,
   - невозможность обратиться к profile-service в обход проверки (если сетевые политики корректны — см. ниже).
3. **Идентификация владельца профиля — только из `X-User-Id`.** Клиент **не** передаёт `user_id`/`profile_id` в запросе. Это гарантирует, что нельзя прочитать/изменить чужой профиль: ID берётся из доверенного заголовка, который выставляет auth-service после проверки JWT. Traefik чистит входящий `X-User-Id` от клиента (`authResponseHeaders` перезаписывают его).
4. **Upsert семантика `PUT /profile`.** Первый `PUT` создаёт профиль для текущего пользователя, последующие — обновляют. Это убирает отдельный шаг «создать профиль» из сценария.
5. **Stateless сервисы, состояние в Postgres.** Один инстанс Postgres с двумя БД (`usersdb`, `profiledb`). При необходимости разнести на два инстанса достаточно поменять `DB_HOST` в ConfigMap'ах.
6. **Два варианта установки:** plain manifests (`deploy/`) и Helm-чарт (`helm/arch-homework`) с теми же ресурсами и параметризацией через `values.yaml`.

## Sequence diagram

### 1. Регистрация и логин

![Registration & login](diagrams/seq-1.png)

```mermaid
sequenceDiagram
    autonumber
    actor C as Client
    participant T as Traefik (arch.homework)
    participant A as auth-service
    participant DBu as Postgres / usersdb

    C->>T: POST /register {username,password,email,phone}
    T->>A: POST /register
    A->>A: bcrypt hash password
    A->>DBu: INSERT users
    DBu-->>A: id
    A-->>T: 201 Created {id,username,email,phone}
    T-->>C: 201 Created

    C->>T: POST /login {username,password}
    T->>A: POST /login
    A->>DBu: SELECT by username
    DBu-->>A: user + password_hash
    A->>A: bcrypt.Compare
    A->>A: JWT sign (sub=user.id)
    A-->>T: 200 {token, expires_in}
    T-->>C: 200 {token}
```

### 2. Защищённый доступ к профилю через ForwardAuth

![ForwardAuth flow](diagrams/seq-2.png)

```mermaid
sequenceDiagram
    autonumber
    actor C as Client
    participant T as Traefik (arch.homework)
    participant A as auth-service /validate
    participant P as profile-service
    participant DBp as Postgres / profiledb

    Note over C,T: Authorization: Bearer <JWT>

    C->>T: GET /profile  (Authorization: Bearer ...)
    T->>A: GET /validate (forwards Authorization)
    A->>A: parse + verify JWT (HS256, iss, aud, exp)

    alt token invalid / missing
        A-->>T: 401
        T-->>C: 401 Unauthorized
    else token valid
        A-->>T: 200, header X-User-Id: <sub>
        T->>P: GET /profile  (X-User-Id injected, Authorization stripped/kept)
        P->>P: ownerID = header X-User-Id
        P->>DBp: SELECT profile WHERE userid=$1
        alt not found
            DBp-->>P: no rows
            P-->>T: 404 profile not found
            T-->>C: 404
        else found
            DBp-->>P: row
            P-->>T: 200 {profile}
            T-->>C: 200 {profile}
        end
    end
```

### 3. Обновление профиля (upsert)

![Update profile](diagrams/seq-3.png)

```mermaid
sequenceDiagram
    autonumber
    actor C as Client
    participant T as Traefik
    participant A as auth-service /validate
    participant P as profile-service
    participant DBp as Postgres / profiledb

    C->>T: PUT /profile {name,surname,city,bio,...}<br/>Authorization: Bearer ...
    T->>A: GET /validate
    A-->>T: 200, X-User-Id: <sub>
    T->>P: PUT /profile (X-User-Id injected)
    P->>DBp: INSERT ... ON CONFLICT (userid) DO UPDATE
    DBp-->>P: profile_id
    P-->>T: 200 {profile}
    T-->>C: 200 {profile}
```

### 4. Изоляция между пользователями

![Isolation](diagrams/seq-4.png)

```mermaid
sequenceDiagram
    autonumber
    actor U2 as User2 (logged in)
    participant T as Traefik
    participant A as auth-service /validate
    participant P as profile-service
    participant DBp as Postgres / profiledb

    Note over U2: Holds JWT of user2 (sub=2).<br/>Tries to read/write user1's profile.

    U2->>T: GET /profile  (Bearer JWT of user2)
    T->>A: GET /validate
    A-->>T: 200, X-User-Id: 2
    T->>P: GET /profile  (X-User-Id: 2)
    P->>DBp: SELECT WHERE userid=2
    DBp-->>P: row of user2 only
    P-->>T: 200 {profile of user2}
    T-->>U2: 200 {profile of user2}

    Note over U2,P: Невозможно адресовать чужой профиль:<br/>API не принимает profile_id/user_id извне,<br/>идентификатор приходит только из X-User-Id.
```

## Замечания по безопасности

- Traefik в ForwardAuth настроен с `authResponseHeaders: [X-User-Id]` — это значит, что заголовок `X-User-Id`, пришедший **от клиента**, перезаписывается значением из ответа `auth-service`. Подделать `X-User-Id` клиент не может.
- Запросы напрямую в `profile-service` (минуя Traefik) внутри кластера на текущем уровне ограничены только namespace'ом. Для prod необходимо добавить `NetworkPolicy`, разрешающий вход в `profile-service` только из pod'ов Traefik.
- JWT_SECRET и DB-креды хранятся в `Secret`. Для prod — внешний секрет-менеджер (Vault/SOPS/ExternalSecrets).
- Пароли — bcrypt (cost по умолчанию).
