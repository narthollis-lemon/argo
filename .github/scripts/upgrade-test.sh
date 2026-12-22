#!/usr/bin/env bash
# Server-side apply each changed app's old manifests, then its new ones on top:
# upgrade-test.sh <base render dir> <head render dir>
# Catches changes that are valid alone but rejected as an update, such as
# switching to the Recreate strategy or editing an immutable field.
# Covers built-in resource types only.
set -uo pipefail

base=$1
head=$2
failed=0

# Pods need a controller-made service account, and hooks are recreated on sync.
filter='select(. != null)
  | select(.apiVersion | test("^(v1|(apps|batch|policy|autoscaling|(networking|rbac\.authorization|scheduling|storage|apiextensions)\.k8s\.io)/v[0-9]+)$"))
  | select(.kind != "Pod")
  | select((.metadata.annotations // {}) | (has("helm.sh/hook") or has("argocd.argoproj.io/hook")) | not)'

apply() {
  yq "$filter" "$1" | kubectl apply --server-side --force-conflicts \
    --field-manager=argocd-controller -f - 2>&1 >/dev/null | grep -v '^Warning:'
  local status=("${PIPESTATUS[@]}")
  [[ ${status[0]} -eq 0 && ${status[1]} -eq 0 ]]
}

namespaces() {
  cat "${1%.yaml}.namespace"
  yq -N '.metadata.namespace // ""' "$1"
}

for new in "$head"/*.yaml; do
  name=$(basename "$new" .yaml)
  old=$base/$name.yaml
  if [[ -f $old ]] && cmp -s "$old" "$new"; then continue; fi

  echo "::group::$name"
  { namespaces "$new"; [[ -f $old ]] && namespaces "$old"; } | sort -u | while read -r ns; do
    [[ -z $ns ]] || kubectl create namespace "$ns" --dry-run=client -o yaml \
      | kubectl apply --server-side --field-manager=ci -f - > /dev/null
  done
  kubectl config set-context --current --namespace="$(cat "$head/$name.namespace")" > /dev/null

  if [[ ! -f $old ]]; then
    echo "No usable base version, testing a fresh install only"
  elif ! apply "$old"; then
    echo "::warning::$name: some base manifests did not apply, so their upgrade is untested"
  fi
  if apply "$new"; then
    echo "ok    $name"
    echo "::endgroup::"
  else
    echo "::endgroup::"
    echo "::error::$name: Kubernetes rejected the new manifests, see the $name group above"
    failed=1
  fi
done

exit $failed
