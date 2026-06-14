# ДЗ 5: Prometheus. Grafana

## Дашборд Grafana

![Дашборд Grafana](img/dashboard.png)

На скриншоте — графики метрик в момент стресс-тестирования сервиса
(после 5–10 минут нагрузки).

---
### JSON дашборд

Дашборд Grafana в формате JSON находится в директории `grafana/`:

- `grafana/user-service-dashboard.json` — общий дашборд со всеми панелями:
  - метрики API сервиса (Latency p50/p95/p99/max, RPS, Error Rate);
  - метрики nginx-ingress-controller (Latency, RPS, Error Rate);
  - системные метрики Kubernetes (CPU и Memory подов приложения);
  - метрики базы данных PostgreSQL (через postgres-exporter).

### Алертинг

В дашборде настроены алерты Grafana на:

- Error Rate (количество 5xx ответов);
- Latency (превышение p95/p99 порогов).

---

## Инструкция по запуску

### Предварительные требования

```bash
# Установить ingress-nginx (если ещё не установлен)
helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --namespace ingress-nginx --create-namespace

# Добавить arch.homework в /etc/hosts (minikube)
echo "$(minikube ip) arch.homework" | sudo tee -a /etc/hosts
```

### Установка kube-prometheus-stack

Prometheus, Grafana и Prometheus Operator (с CRD `ServiceMonitor`)
ставятся одной командой из чарта `kube-prometheus-stack`:

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace
```

### Установка сервиса с метриками

Метрики приложения и PostgreSQL снимаются Prometheus'ом автоматически через
`ServiceMonitor`. Для приложения он включён в чарте
(`servicemonitor.enabled: true`), для PostgreSQL — через настройки Bitnami
subchart прямо в `values.yaml`:

```yaml
postgresql:
  metrics:
    enabled: true
    serviceMonitor:
      enabled: true
```

Установка чарта:

```bash
helm install user-service ./helm/user-service \
  --namespace otus --create-namespace
```

### Доступ к Grafana

```bash
# Проброс порта для доступа к Grafana
kubectl port-forward svc/prometheus-grafana 3000:80

# URL для доступа
# http://localhost:3000

# Получение пароля администратора
kubectl get secret prometheus-grafana \
  -o jsonpath="{.data.admin-password}" | base64 --decode
```

### Подключение datasource в Grafana

1. Перейдите в Grafana по адресу <http://localhost:3000>.
2. В меню слева выберите **Connections → Data Sources**.
3. Нажмите **Add data source** и выберите **Prometheus**.
4. В поле URL укажите адрес сервиса Prometheus
   (внутри кластера обычно `http://prometheus-operated:9090`
   или `http://prometheus-server:80`).
5. Нажмите **Save & Test**.

### Импорт дашборда

1. В меню Grafana выберите **Dashboards → New → Import**.
2. Загрузите файл `grafana/user-service-dashboard.json`.
3. Выберите ранее подключённый datasource Prometheus.

---

## Проверка работы

После установки сервиса и запуска нагрузочного тестирования можно
наблюдать метрики на дашборде Grafana.

### Запуск тестов

```bash
k6 run test/load-test.js --env BASE_URL=http://arch.homework
```
