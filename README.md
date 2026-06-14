# Backend for frontends. Apigateway

- **auth-service** (Go, JWT, Postgres) — регистрация и выдача токенов
  - `POST /register` — регистрация (username, password, email, phone)
  - `POST /login` — логин, выдаёт JWT (Bearer)
  - `GET  /validate` — внутренний, для Traefik ForwardAuth; при успешной валидации добавляет в заголовки `X-User-Id`
  - `GET  /health`
- **profile-service** (Go, Postgres) — профиль пользователя
  - `GET  /profile` — профиль текущего пользователя (по `X-User-Id` от Traefik)
  - `PUT  /profile` — обновление профиля текущего пользователя (upsert)
  - `POST /profile/list` — поиск (внутренний, не защищён ForwardAuth в текущей конфигурации)

Всё доступно по хосту `arch.homework`.

## Описание архитектурного решения и схема взаимодействия сервисов

Подробное описание + sequence-диаграммы (Mermaid и PNG): [`docs/architecture.md`](docs/architecture.md).

### Поток запроса

```
 curl -> Traefik (host arch.homework)
          |
          +-- /register, /login --> auth-service ---> Postgres(usersdb)
          |
          +-- /profile (ForwardAuth) --> auth-service /validate
                                          |        \---- 401 если токена нет / невалиден
                                          v 200 + X-User-Id
                                       profile-service --> Postgres(profiledb)
```

Один инстанс Postgres, две логические БД: `usersdb` (auth) и `profiledb` (profile).

## Структура репозитория

```
.
├── README.md
├── services/
│   ├── auth-service/        # Go: cmd/, internal/, Dockerfile
│   └── profile-service/     # Go: main.go, internal/, Dockerfile
├── deploy/                  # plain Kubernetes manifests (kubectl apply)
└── helm/arch-homework/      # Helm-чарт с тем же содержимым
```

## Сборка и публикация образов в Docker Hub

Образы в манифестах и Helm-чарте: `mblkuta/auth-service:latest`, `mblkuta/profile-service:latest`.

```bash
docker login

# k8s-ноды обычно amd64; на Apple Silicon собираем через buildx,
# иначе получим "exec format error" в podaх.
docker buildx create --use --name arch-builder 2>/dev/null || true

docker buildx build --platform linux/amd64 \
  -t mblkuta/auth-service:latest \
  --push services/auth-service

docker buildx build --platform linux/amd64 \
  -t mblkuta/profile-service:latest \
  --push services/profile-service
```

Если нужны multi-arch образы: `--platform linux/amd64,linux/arm64`.

## Установка

Необходим Traefik v2/v3

```bash
helm repo add traefik https://traefik.github.io/charts
helm repo update

helm install traefik traefik/traefik \
  -n traefik \
  --create-namespace
```

### Установка с помощью манифестов

```bash
kubectl apply -f deploy/
kubectl -n arch-hw rollout status deploy/auth-service
kubectl -n arch-hw rollout status deploy/profile-service
```

Namespace: **`arch-hw`** (создаётся первым манифестом).

### Установка с помощью Helm

```bash
helm upgrade --install arch-homework helm/arch-homework
# или с переопределением:
helm upgrade --install arch-homework helm/arch-homework \
  --set image.auth.tag=local \
  --set image.profile.tag=local \
  --set auth.jwtSecret=$(openssl rand -hex 32)
```

## Проверка

```bash
echo "127.0.0.1 arch.homework" | sudo tee -a /etc/hosts   # если нужно

# регистрация
curl -X POST http://arch.homework/register \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"p@ss","email":"a@ex.com","phone":"+1"}'

# логин -> token
TOKEN=$(curl -s -X POST http://arch.homework/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"p@ss"}' | jq -r .token)

# без токена -> 401
curl -i http://arch.homework/profile

# с токеном: первый GET -> 404 (профиля ещё нет), PUT -> создаёт/обновляет
curl -i -X PUT http://arch.homework/profile \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"name":"Alice","surname":"Doe","city":"Berlin","bio":"hi"}'

curl -i http://arch.homework/profile -H "Authorization: Bearer $TOKEN"
```

## Postman / newman

Сценарные тесты по ТЗ лежат в [`postman/`](postman/). Быстрый запуск:

```bash
newman run postman/arch-homework.postman_collection.json \
  -e postman/arch-homework.postman_environment.json \
  --reporters cli --reporter-cli-show-timestamps --verbose
```

Подробности: [`postman/README.md`](postman/README.md).

## Требования

- Kubernetes-кластер с установленным **Traefik v2/v3** (CRDs `IngressRoute`, `Middleware`).
- Traefik слушает entryPoint `web` на 80 и принимает Host `arch.homework`.
- StorageClass по умолчанию для PVC Postgres.
