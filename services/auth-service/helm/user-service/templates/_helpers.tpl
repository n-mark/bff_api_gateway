{{/*
Expand the name of the chart.
*/}}
{{- define "user-service.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "user-service.fullname" -}}
{{- printf "%s" (include "user-service.name" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Fully qualified PostgreSQL service name (Bitnami subchart convention).
Bitnami генерирует имя сервиса как "<release>-postgresql".
Если config.dbHost задан явно — используется оно (для внешней БД).
*/}}
{{- define "user-service.postgresHost" -}}
{{- .Values.config.dbHost | default (printf "%s-postgresql" .Release.Name) }}
{{- end }}

{{/*
PostgreSQL database name — читается из postgresql.auth.database.
*/}}
{{- define "user-service.postgresDatabase" -}}
{{- .Values.postgresql.auth.database }}
{{- end }}

{{/*
PostgreSQL username — читается из postgresql.auth.username.
*/}}
{{- define "user-service.postgresUser" -}}
{{- .Values.postgresql.auth.username }}
{{- end }}

{{/*
PostgreSQL password — читается из postgresql.auth.password.
*/}}
{{- define "user-service.postgresPassword" -}}
{{- .Values.postgresql.auth.password }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "user-service.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
app.kubernetes.io/name: {{ include "user-service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "user-service.selectorLabels" -}}
app.kubernetes.io/name: {{ include "user-service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
