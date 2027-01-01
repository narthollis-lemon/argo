#!/usr/bin/env bash
# Turn the CRDs in rendered manifests into strict JSON schemas for kubeconform:
# crd-schemas.sh <render dir> <schema dir>
# These match the versions we deploy, unlike the public CRD catalog.
set -euo pipefail

mkdir -p "$2"
for file in "$1"/*.yaml; do
  yq -o=json -I=0 'select(.kind == "CustomResourceDefinition")' "$file"
done | jq -c '
  def strict: walk(
    if type != "object" then .
    else
      (if (.properties | type) == "object" and (has("additionalProperties") | not)
          and ."x-kubernetes-preserve-unknown-fields" != true
          and ."x-kubernetes-embedded-resource" != true
        then .additionalProperties = false else . end)
      | (if ."x-kubernetes-int-or-string" == true
          then del(.type, .format) | .type = ["integer", "string"] else . end)
      | (if .nullable == true and (.type | type) == "string"
          then .type = [.type, "null"] else . end)
    end);
  .spec as $s | $s.versions[] | select(.schema.openAPIV3Schema)
  | {file: "\($s.group)_\($s.names.kind | ascii_downcase)_\(.name).json",
     # Some CRDs leave these out, but Kubernetes allows them on everything.
     schema: (.schema.openAPIV3Schema | strict
       | .properties = {apiVersion: {type: "string"}, kind: {type: "string"}, metadata: {type: "object"}}
         + .properties)}' \
| while IFS= read -r line; do
    jq -c .schema <<< "$line" > "$2/$(jq -r .file <<< "$line")"
  done
echo "$(find "$2" -name '*.json' | wc -l) CRD schemas"
