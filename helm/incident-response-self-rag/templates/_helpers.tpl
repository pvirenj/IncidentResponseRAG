{{- define "incident-response-self-rag.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "incident-response-self-rag.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "incident-response-self-rag.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "incident-response-self-rag.labels" -}}
helm.sh/chart: {{ include "incident-response-self-rag.chart" . }}
{{ include "incident-response-self-rag.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "incident-response-self-rag.selectorLabels" -}}
app.kubernetes.io/name: {{ include "incident-response-self-rag.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "incident-response-self-rag.dataClaimName" -}}
{{- if .Values.persistence.data.existingClaim -}}
{{- .Values.persistence.data.existingClaim -}}
{{- else -}}
{{- printf "%s-data" (include "incident-response-self-rag.fullname" .) -}}
{{- end -}}
{{- end -}}

{{- define "incident-response-self-rag.uploadsClaimName" -}}
{{- if .Values.persistence.uploads.existingClaim -}}
{{- .Values.persistence.uploads.existingClaim -}}
{{- else -}}
{{- printf "%s-uploads" (include "incident-response-self-rag.fullname" .) -}}
{{- end -}}
{{- end -}}
