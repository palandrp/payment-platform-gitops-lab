# Gateway bootstrap and reconciliation

## Ownership and prerequisites

- Gateway API CRDs: v1.5.1, standard channel.
- NGINX Gateway Fabric (NGF): Helm release `ngf` in `nginx-gateway`, chart version 2.6.7.
- Observed OCI chart digest: `sha256:5fd07b74794d4d21d3e5c14ec9cbf932384397a9f6c9af19cbcb49e0d6c7f06f`. Compare the pulled digest with this value; installation is version-pinned, not digest-pinned.
- Helm owns the GatewayClass and NginxProxy; NGF reconciles its generated data-plane Service and workloads. Do not apply a separate Service manifest for `nginx-gateway-nginx`.
- The platform operator applies `nginx-gateway.yaml` via SSA (`platform-bootstrap`). SSA is operator-triggered; existing managers may co-own fields.
- Argo CD owns the payment application's HTTPRoute through its Helm chart; do not apply that route here.
- A working Kubernetes cluster, kubectl, Helm, jq, curl, network access, and the `payment-demo` namespace are prerequisites. External HAProxy, DNS and CNI are outside this bootstrap.

## Existing cluster (validated workflow)

From the repository root, use the lab context:

```bash
CTX=kubethw
[[ "$(kubectl config current-context)" == "$CTX" ]] || exit 1
bash infrastructure/gateway/bootstrap.sh check "$CTX"
bash infrastructure/gateway/bootstrap.sh apply "$CTX"
bash infrastructure/gateway/bootstrap.sh check "$CTX"
```

`check` performs server-side dry-run; `apply` refuses changes to an existing spec. Inspect the diff and managed fields on failure. Neither mode upgrades Helm or installs CRDs.

## Fresh cluster (recovery recipe; not yet exercised end-to-end)

For a new cluster without Gateway API CRDs or the `ngf` release. Verify upstream compatibility before installation; review versions and ownership if either already exists.

```bash
CTX=kubethw
[[ "$(kubectl config current-context)" == "$CTX" ]] || exit 1
kubectl --context "$CTX" apply --server-side -f \
  https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.5.1/standard-install.yaml
kubectl --context "$CTX" wait --for=condition=Established --timeout=120s \
  crd/gateways.gateway.networking.k8s.io crd/httproutes.gateway.networking.k8s.io
helm --kube-context "$CTX" install ngf \
  oci://ghcr.io/nginx/charts/nginx-gateway-fabric \
  --version 2.6.7 --namespace nginx-gateway --create-namespace \
  -f infrastructure/gateway/ngf-values.json --wait --timeout 180s
kubectl --context "$CTX" wait --for=condition=Accepted --timeout=120s gatewayclass/nginx
```

Fresh installation requires the certificate hooks. Create `payment-demo` before running `bootstrap.sh apply`; reserve NodePort 30080 and configure HAProxy/DNS separately. Deploy Argo CD and the payment application using their manifests and runbook.

## Verification

```bash
kubectl -n default get gateway nginx-gateway -o json | jq '.status'
kubectl -n default get svc nginx-gateway-nginx -o json | jq '.spec | {type,externalTrafficPolicy,ports}'
kubectl -n payment-demo get httproute mock-payment-api -o json | jq '.status.parents'
kubectl -n argocd get application mock-payment-api
```

Expect Gateway Accepted=True and Programmed=True; the payment route Accepted=True and ResolvedRefs=True for its intended parent; NodePort 30080/TCP with `externalTrafficPolicy: Cluster`. From a network path known to be healthy, set `NODE_IP` locally and test the payment route:

```bash
: "${NODE_IP:?set NODE_IP to a verified healthy node address}"
curl -fsS --max-time 10 -H 'Host: payment.lab.internal' \
  "http://${NODE_IP}:30080/api/v1/info" -w '\nmock-payment-api: HTTP %{http_code}\n'
```

Expect HTTP 200 and the mock API response. Direct NodePort checks do not validate every HAProxy backend or uninterrupted traffic.

## Drift and recovery

Review `helm get values ngf -n nginx-gateway --all`, the live NginxProxy and the generated Service. A previous release revision used `Local` even though the live policy was `Cluster`. Revision 1 uses `Local`, which can drop traffic sent to nodes without a local NGINX endpoint. Before rollback or upgrade, inspect certificate hooks, rendered diffs and live health. Resolve SSA conflicts by reconciling field ownership before applying changes.

[Observed reconciliation and adoption evidence](../evidence/2026-11-28-gateway-bootstrap-validation.md).

Upstream references: [NGF v2.6.7](https://github.com/nginx/nginx-gateway-fabric/tree/v2.6.7), [Gateway API v1.5.1](https://github.com/kubernetes-sigs/gateway-api/releases/tag/v1.5.1).
