#!/usr/bin/env bash
# Render every app the way Argo CD does: render.sh <repo dir> <output dir>
# Writes <app>.yaml and <app>.namespace for each app that renders, and exits
# non-zero if any app fails.
set -uo pipefail

repo=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
: "${KUBE_VERSION:?}" "${CLUSTER:?}"

api_args=()
while read -r v; do api_args+=(--api-versions "$v"); done \
  < "$(dirname "$(realpath "$0")")/../api-versions.txt"

failed=0

render() { # <app name> <path> <namespace> [config file]
  local name=$1 dir=$repo/$2 ns=$3 config=${4:-} log
  log=$(mktemp)
  if [[ -f $dir/Chart.yaml ]]; then
    render_helm "$name" "$dir" "$ns" "$config"
  else
    kustomize build "$dir"
  fi > "$out/$name.yaml" 2> "$log"
  if [[ $? -eq 0 ]]; then
    echo "$ns" > "$out/$name.namespace"
    echo "ok    $name"
  else
    rm -f "$out/$name.yaml"
    echo "FAIL  $name"
    sed 's/^/      /' "$log"
    echo "::error file=$2::$name failed to render"
    failed=1
  fi
}

render_helm() {
  local name=$1 dir=$2 ns=$3 config=$4 url crds=(--include-crds)
  if [[ -n $config && $(yq '.spec.helm.skipCrds // false' "$config") == true ]]; then
    crds=(--skip-crds)
  fi
  while read -r url; do
    helm repo add "repo-$(sha256sum <<< "$url" | cut -c1-12)" "$url" --force-update >&2 || return 1
  done < <(yq '.dependencies[].repository | select(test("^https?://"))' "$dir/Chart.yaml" | sort -u)
  helm dependency build "$dir" >&2 || return 1
  helm template "$name" "$dir" --namespace "$ns" --kube-version "$KUBE_VERSION" \
    "${api_args[@]}" "${crds[@]}"
}

shopt -s nullglob
for config in "$repo"/infra/*/configs/"$CLUSTER".yaml "$repo"/apps/*/configs/"$CLUSTER"/*.yaml; do
  rel=${config#"$repo"/}
  IFS=/ read -r group app _ <<< "$rel"
  name=$CLUSTER-$app
  instance=$(basename "$config" .yaml)
  if [[ $group == apps && $instance != "$app" ]]; then name+=-$instance; fi
  render "$name" "$group/$app" "$(yq '.metadata.namespace' "$config")" "$config"
done
for dir in "$repo"/bootstrap/*/; do
  app=$(basename "$dir")
  render "bootstrap-$app" "bootstrap/$app" argocd
done

exit $failed
