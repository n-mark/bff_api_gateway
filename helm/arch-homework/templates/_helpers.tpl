{{/*
Common helpers
*/}}
{{- define "arch.namespace" -}}
{{- .Values.global.namespace -}}
{{- end -}}

{{- define "arch.host" -}}
{{- .Values.global.host -}}
{{- end -}}
