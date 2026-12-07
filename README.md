# Kubernetes Hard-Way → GitOps Platform

GitLab CI builds a Python mock payment API and promotes its image tag in Git. Argo CD reconciles the Helm chart on a self-managed, multi-node Kubernetes cluster. NGINX Gateway Fabric routes application traffic through Gateway API.

## Architecture

```text
GitLab CI ──► Container Registry
    │                 │
    ▼                 │ image pull
GitLab main           │
    │                 │
    ▼                 ▼
Argo CD ──► Kubernetes Deployment

Clients ──► HAProxy :80 ──► NodePort :30080
                              │
                       NGINX Gateway Fabric
                              │
                          HTTPRoute
                              │
                       mock-payment-api
```

Kubernetes v1.36.2, two control-plane nodes, two workers, two etcd voters and one external HAProxy instance. The cluster follows [Kubernetes the Hard Way](https://github.com/mmumshad/kubernetes-the-hard-way), with workloads permitted on the control-plane nodes. See [architecture](docs/architecture.md) for component ownership and failure domains.

## Repository

| Path | Contents |
| --- | --- |
| `app/`, `tests/`, `Dockerfile` | Mock HTTP API, unit tests, non-root image |
| `.gitlab-ci.yml` | Validation, rootless BuildKit build, image promotion |
| `charts/mock-payment-api/` | Deployment, Service, HTTPRoute, optional HPA |
| `gitops/` | Argo CD Application and AppProject |
| `infrastructure/gateway/` | NGF values and Gateway bootstrap |
| `infrastructure/argocd/` | Namespace RBAC, cluster registration and security checks |
| `docs/` | Architecture, ADRs, runbooks and experiment results |

## Local validation

Requires Python 3.12+ and Helm. The API has no third-party Python dependencies.

```bash
python3 -m unittest discover -s tests -v
helm lint charts/mock-payment-api --strict
helm template mock-payment-api charts/mock-payment-api --namespace payment-demo
helm template mock-payment-api charts/mock-payment-api --namespace payment-demo --set autoscaling.enabled=true
```

## Delivery

GitLab is the deployment source; GitHub is its push mirror. CI publishes the image under the full source commit SHA and updates `image.repository` and `image.tag` in Helm values. Argo CD tracks `main`, with automated sync and self-healing enabled and pruning disabled. CI has no Kubernetes credentials.

## Operations

- [Gateway bootstrap](docs/runbooks/gateway-bootstrap.md)
- [Argo CD hardening and recovery](docs/runbooks/argocd-hardening.md)

## Validation results

| Experiment | Result |
| --- | --- |
| [CI/CD and routing](docs/evidence/2026-11-17-gitops-validation.md) | Pipeline, image promotion, automatic sync and HTTP routing passed |
| [Gateway reconciliation](docs/evidence/2026-11-28-gateway-bootstrap-validation.md) | Helm revision 2; SSA reapplication preserved spec and generation |
| [Argo CD authorization and recovery](docs/evidence/2026-11-29-argocd-hardening-recovery.md) | Namespace-scoped RBAC; self-heal 26 s; Repo Server recovery 54 s |

Runtime HPA scaling and full CNI recovery remain untested. Metrics Server v0.9.0 is running; node and application CPU/memory metrics are available.
