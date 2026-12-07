#!/usr/bin/env bash
# Verify scoped Argo CD configuration as a cluster administrator.
set -euo pipefail
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
CTX=${1:-kubethw}
[[ $(kubectl config current-context) == "$CTX" ]]
k() { kubectl --context "$CTX" "$@"; }

# Compare only the managed config keys, not unrelated settings.
for name in argocd-cm argocd-rbac-cm; do
  k -n argocd get cm "$name" -o json | jq -e --slurpfile expected "$DIR/$name-patch.json" '
    .data as $live | $expected[0].data | to_entries | all(.[]; $live[.key] == .value)' >/dev/null
  echo "$name: PASS"
done
k -n argocd get appproject default -o json | jq -e --slurpfile expected "$DIR/default-project-patch.json" '
  .spec as $live | $expected[0].spec | to_entries | all(.[]; ($live[.key] // []) == .value)' >/dev/null
echo 'Default project: PASS'
k -n argocd get secret cluster-in-cluster-scoped -o json | jq -e '
  .metadata.labels["argocd.argoproj.io/secret-type"] == "cluster" and
  (.data.name | @base64d) == "in-cluster" and
  (.data.server | @base64d) == "https://kubernetes.default.svc" and
  (.data.namespaces | @base64d) == "payment-demo" and
  (.data.clusterResources | @base64d) == "false" and
  (.data.config | @base64d | fromjson) == {}' >/dev/null
echo 'Cluster scope: PASS'
for sa in argocd-application-controller argocd-server; do
  [[ -z $(k get clusterrolebinding "$sa" --ignore-not-found -o name) ]]
done
echo 'Broad bindings absent: PASS'
check() {
  local sa=$1 expected=$2 ns=$3 verb=$4 resource=$5 result rc=0
  local -a scope=()
  if [[ $ns != - ]]; then scope=(-n "$ns"); fi
  result=$(k auth can-i "$verb" "$resource" --as="system:serviceaccount:argocd:$sa" \
    --as-group=system:serviceaccounts --as-group=system:serviceaccounts:argocd \
    --as-group=system:authenticated "${scope[@]}") || rc=$?
  printf '%s %s %s %s: %s\n' "$sa" "$ns" "$verb" "$resource" "$result"
  [[ $result == "$expected" && ( $rc == 0 || ( $rc == 1 && $result == no ) ) ]]
}
while read -r sa expected ns verb resource; do
  check "argocd-$sa" "$expected" "$ns" "$verb" "$resource"
done <<'CHECKS'
application-controller yes payment-demo list deployments.apps
application-controller yes payment-demo watch deployments.apps
application-controller yes payment-demo create deployments.apps
application-controller yes payment-demo patch deployments.apps
application-controller yes payment-demo delete deployments.apps
application-controller yes payment-demo create services
application-controller yes payment-demo create httproutes.gateway.networking.k8s.io
application-controller yes payment-demo list pods
application-controller yes payment-demo list replicasets.apps
application-controller yes argocd list applications.argoproj.io
application-controller yes - create selfsubjectaccessreviews.authorization.k8s.io
application-controller no payment-demo get secrets
application-controller no payment-demo list secrets
application-controller yes payment-demo get horizontalpodautoscalers.autoscaling
application-controller yes payment-demo list horizontalpodautoscalers.autoscaling
application-controller yes payment-demo watch horizontalpodautoscalers.autoscaling
application-controller yes payment-demo create horizontalpodautoscalers.autoscaling
application-controller yes payment-demo update horizontalpodautoscalers.autoscaling
application-controller yes payment-demo patch horizontalpodautoscalers.autoscaling
application-controller yes payment-demo delete horizontalpodautoscalers.autoscaling
application-controller no default create horizontalpodautoscalers.autoscaling
application-controller no kube-system create horizontalpodautoscalers.autoscaling
application-controller no default create deployments.apps
application-controller no kube-system create deployments.apps
application-controller no kube-system get secrets
application-controller no - create namespaces
application-controller no - create clusterroles.rbac.authorization.k8s.io
application-controller no - create clusterrolebindings.rbac.authorization.k8s.io
application-controller no - create customresourcedefinitions.apiextensions.k8s.io
server yes payment-demo get deployments.apps
server yes payment-demo get horizontalpodautoscalers.autoscaling
server yes payment-demo list horizontalpodautoscalers.autoscaling
server yes payment-demo watch horizontalpodautoscalers.autoscaling
server no payment-demo create horizontalpodautoscalers.autoscaling
server no payment-demo update horizontalpodautoscalers.autoscaling
server no payment-demo patch horizontalpodautoscalers.autoscaling
server no payment-demo delete horizontalpodautoscalers.autoscaling
server no kube-system get horizontalpodautoscalers.autoscaling
server yes payment-demo get pods/log
server yes payment-demo list pods
server yes argocd get applications.argoproj.io
server no payment-demo create deployments.apps
server no payment-demo patch deployments.apps
server no payment-demo delete deployments.apps
server no payment-demo get secrets
server no kube-system get secrets
server no - create clusterroles.rbac.authorization.k8s.io
server no - create clusterrolebindings.rbac.authorization.k8s.io
CHECKS
k -n argocd get application mock-payment-api -o json | jq -e '
  .spec.project == "payment-demo" and .status.sync.status == "Synced" and
  .status.health.status == "Healthy" and ((.status.conditions // []) | length == 0)' >/dev/null
k -n argocd get appproject payment-demo -o json | jq -e '
  .spec.clusterResourceWhitelist == [] and
  any(.spec.namespaceResourceWhitelist[]; .group == "autoscaling" and .kind == "HorizontalPodAutoscaler")' >/dev/null
echo 'HPA project permission: PASS'
# Run this check at steady state, not during a scaling transition.
HPA=$(k -n payment-demo get hpa mock-payment-api --ignore-not-found -o json)
if [[ -n "$HPA" ]]; then
  MIN=$(jq -er '.spec.minReplicas' <<< "$HPA")
  MAX=$(jq -er '.spec.maxReplicas' <<< "$HPA")
else
  MIN=2
  MAX=2
fi
k -n payment-demo get deployment mock-payment-api -o json | jq -e \
  --argjson min "$MIN" --argjson max "$MAX" '
  .spec.replicas >= $min and .spec.replicas <= $max and
  .status.readyReplicas == .spec.replicas' >/dev/null
echo 'Scoped Argo CD configuration: PASS'
