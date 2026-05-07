{{/*
============================================================
_helpers.tpl — Named templates (like functions/macros) that
are REUSED across multiple template files.
WHY: DRY principle (Don't Repeat Yourself). If your app name
logic changes, you update it here ONCE and all templates benefit.
Helm convention: files starting with _ are NOT rendered as K8s
manifests — they only contain helper definitions.
============================================================
*/}}

{{/*
karaf-chart.name
PURPOSE: Returns the chart name, truncated to 63 chars.
WHY 63: Kubernetes label values must be <= 63 characters (DNS label limit).
The 'trunc 63' ensures we never exceed this limit.
'trimSuffix "-"' removes trailing dashes from truncation edge cases.
*/}}
{{- define "karaf-chart.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
karaf-chart.fullname
PURPOSE: Generates the full release name used for resource names.
WHY: Resource names in K8s must be unique within a namespace.
Combining release name + chart name ensures uniqueness even when
multiple releases of the same chart coexist.
Example output: "myrelease-karaf-chart"
*/}}
{{- define "karaf-chart.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
karaf-chart.chart
PURPOSE: Returns "chartname-chartversion" string.
Used in the "helm.sh/chart" label so you can see exactly which
chart version deployed a resource (audit trail).
*/}}
{{- define "karaf-chart.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
karaf-chart.labels
PURPOSE: Standard set of labels applied to EVERY K8s resource.
WHY: Labels are the primary way to select, filter, and group resources.
These follow the official Kubernetes recommended labels standard:
https://kubernetes.io/docs/concepts/overview/working-with-objects/common-labels/

app.kubernetes.io/name      → the app name (for selectors)
helm.sh/chart               → chart name + version (audit)
app.kubernetes.io/instance  → the Helm release name (multi-instance support)
app.kubernetes.io/version   → the app version (e.g., 4.2.16)
app.kubernetes.io/managed-by → "Helm" (so operators know this is Helm-managed)
*/}}
{{- define "karaf-chart.labels" -}}
helm.sh/chart: {{ include "karaf-chart.chart" . }}
{{ include "karaf-chart.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
karaf-chart.selectorLabels
PURPOSE: A SUBSET of labels used for Pod selectors in Services
and Deployments. Must be IMMUTABLE after first deployment.
WHY separate from labels: Selector labels are used in spec.selector
which cannot be changed after creation. Other labels (like chart
version) change with every upgrade — so they must NOT be in selectors.
*/}}
{{- define "karaf-chart.selectorLabels" -}}
app.kubernetes.io/name: {{ include "karaf-chart.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
karaf-chart.serviceAccountName
PURPOSE: Returns the service account name.
WHY: Centralises the SA name logic — if SA creation is disabled,
use "default". Otherwise use the full release name.
Using "default" SA is NOT recommended in production (too broad permissions),
but this gives operators a safe fallback.
*/}}
{{- define "karaf-chart.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "karaf-chart.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
