# Gateway bootstrap and reconciliation

## Ownership and prerequisites

- Canonical source: GitLab. GitHub is a read-only mirror of Git history for review.
- Gateway API CRDs: v1.5.1, standard channel (observed).
- NGINX Gateway Fabric (NGF): Helm release `ngf` in `nginx-gateway`, chart version 2.6.7.
- Observed OCI chart digest: `sha256:5fd07b74794d4d21d3e5c14ec9cbf932384397a9f6c9af19cbcb49e0d6c7f06f`. The commands pin the version; compare the reported digest before installation. They do not enforce a digest lock.
- Helm owns the GatewayClass and NginxProxy; NGF reconciles its generated data-plane Service and workloads. Do not apply a separate Service manifest for `nginx-gateway-nginx`.
- The platform operator applies `nginx-gateway.yaml` via SSA (`platform-bootstrap`). This is an explicit bootstrap, not a continuously running GitOps controller. Existing managers may co-own fields.
- Argo CD owns the payment application's HTTPRoute through its Helm chart; do not apply that route here.
- A working Kubernetes cluster, kubectl, Helm, jq, curl, network access, and the `payment-demo` namespace are prerequisites. External HAProxy, DNS and CNI are outside this bootstrap.

## Existing cluster (validated workflow)

From the repository root, select and confirm the intended context. The following helper defaults to a read-only check and refuses to change an existing spec if the dry-run differs:

```bash
CTX=$(kubectl config current-context)
bash infrastructure/gateway/bootstrap.sh check "$CTX"
bash infrastructure/gateway/bootstrap.sh apply "$CTX"
bash infrastructure/gateway/bootstrap.sh check "$CTX"
```

The helper is a packaged equivalent of the tested SSA procedure, not itself a separately observed test until executed. It deliberately refuses unexpected drift instead of forcing conflicts. If it fails, inspect the live spec and managed fields before deciding on an intentional change. No Helm upgrade or CRD installation is performed by the helper.

## Fresh cluster (recovery recipe; not yet exercised end-to-end)

Use only on the intended new lab cluster. If Gateway API CRDs or a Helm release already exist, stop and review their versions and ownership rather than replacing them blindly. Inspect the upstream release and verify compatibility before installation.

```bash
CTX=$(kubectl config current-context)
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

Do not use `--no-hooks` for a fresh Helm installation; the chart's certificate hooks must run. Ensure the application namespace exists first; then run the helper with `apply`. Bootstrap Argo CD and the payment application separately using the existing project/application manifests. The NodePort must be available and external HAProxy and DNS must be configured independently.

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

Review `helm get values ngf -n nginx-gateway --all`, the live NginxProxy and the generated Service. A previous release revision used `Local` even though the live policy was `Cluster`. Do not blindly roll back to revision 1: that policy may break requests sent to nodes without a local NGINX endpoint. Review certificate hooks, differences in rendered objects and live health before any future Helm upgrade. Do not force SSA ownership conflicts or delete working Gateway resources to resolve drift.

[Observed reconciliation and adoption evidence](../evidence/2026-11-28-gateway-bootstrap-validation.md).

Upstream references: [NGF v2.6.7](https://github.com/nginx/nginx-gateway-fabric/tree/v2.6.7), [Gateway API v1.5.1](https://github.com/kubernetes-sigs/gateway-api/releases/tag/v1.5.1).
