{{- $version := .Get 0 -}}
{{- partial (printf "table-config-%s.md" $version) . -}}
