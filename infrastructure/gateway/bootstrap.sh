#!/usr/bin/env bash
# Bootstrap only the shared Gateway. NGF is installed via Helm separately.
set -euo pipefail
MODE=${1:-}
CONTEXT=${2:-}
if [[ "$MODE" != check && "$MODE" != apply ]] || [[ -z "$CONTEXT" ]]; then
  echo "Usage: $0 {check|apply} KUBE_CONTEXT" >&2; exit 2
fi
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
MANAGER=platform-bootstrap
K=(kubectl --context "$CONTEXT")
H=(helm --kube-context "$CONTEXT" -n nginx-gateway)

# Do not mutate CRDs, Helm release, Service, or application resources.
"${K[@]}" get crd gateways.gateway.networking.k8s.io -o json |
  jq -e '.metadata.annotations | .["gateway.networking.k8s.io/bundle-version"] == "v1.5.1" and .["gateway.networking.k8s.io/channel"] == "standard"' >/dev/null
"${H[@]}" list -o json |
  jq -e 'any(.[]; .name == "ngf" and .chart == "nginx-gateway-fabric-2.6.7" and .status == "deployed")' >/dev/null
"${H[@]}" get values ngf --all -o json |
  jq -e '.nginx.service | .type == "NodePort" and .externalTrafficPolicy == "Cluster" and any(.nodePorts[]; .listenerPort == 80 and .port == 30080)' >/dev/null
"${K[@]}" -n nginx-gateway get nginxproxy ngf-proxy-config -o json |
  jq -e '.spec.kubernetes.service | .type == "NodePort" and .externalTrafficPolicy == "Cluster" and any(.nodePorts[]; .listenerPort == 80 and .port == 30080)' >/dev/null
"${K[@]}" get gatewayclass nginx -o json |
  jq -e '.spec.controllerName == "gateway.nginx.org/nginx-gateway-controller" and any(.status.conditions[]?; .type == "Accepted" and .status == "True")' >/dev/null
"${K[@]}" get ns payment-demo >/dev/null

files=(nginx-gateway.yaml)
resources=(gateway/nginx-gateway)
for i in "${!files[@]}"; do
  live=$("${K[@]}" -n default get "${resources[$i]}" --ignore-not-found -o json)
  proposed=$("${K[@]}" apply --server-side --field-manager="$MANAGER" --dry-run=server -f "$DIR/${files[$i]}" -o json)
  if [[ -n "$live" ]]; then
    # Guard against changing an existing specification; review intentional drift separately.
    diff -u <(jq -S '.spec' <<< "$live") <(jq -S '.spec' <<< "$proposed")
  fi
  echo "${resources[$i]}: dry-run PASS"
done
if [[ "$MODE" == apply ]]; then
  for f in "${files[@]}"; do
    "${K[@]}" apply --server-side --field-manager="$MANAGER" -f "$DIR/$f"
  done
fi
