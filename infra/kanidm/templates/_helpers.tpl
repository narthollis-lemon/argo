{{- define "kanidm.themeName" -}}
kanidm-theme-{{ printf "%s%s" (.Files.Get "theme/override.css") (.Files.Get "theme/inter.woff2" | b64enc) | sha256sum | trunc 8 }}
{{- end }}
