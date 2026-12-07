# Architecture

## Cluster

| Component | Configuration |
| --- | --- |
| Kubernetes | v1.36.2, manually installed |
| Nodes | Two control-plane/worker VMs and two worker VMs |
| OS / runtime | Ubuntu 22.04.5 / containerd 2.2.1 |
| Networking | Weave Net, kube-proxy, two CoreDNS replicas |
| etcd | Two voting members |
| API entry point | HAProxy TCP 6443 → both API servers |
| HTTP entry point | HAProxy TCP 80 → NodePort 30080, round-robin (observed configuration) |
| Gateway | NGF 2.6.7, Gateway API v1.5.1 standard |
| Gateway Service | NodePort, `externalTrafficPolicy: Cluster` |
| Metrics | Metrics Server v0.9.0; `metrics.k8s.io/v1beta1` available |
| Storage | No StorageClass, PV or PVC in the initial inventory |

## Delivery and ownership

GitLab CI validates Python and Helm, publishes a commit-SHA-tagged image using rootless BuildKit, and promotes the image reference in Git. Promotion is serialized and rejects stale source commits. Argo CD pulls the desired state from GitLab; GitHub mirrors the repository. See [ADR-0001](decisions/0001-canonical-gitops-repository.md).

| Owner | Resources |
| --- | --- |
| Platform operator | Gateway API CRDs, NGF Helm release, shared Gateway, Argo CD configuration and RBAC, Metrics Server |
| NGF | Gateway data-plane Deployment and Service |
| Argo CD | Payment Deployment, Service and HTTPRoute |

The payment route uses `payment.lab.internal` and the `http` listener of `default/nginx-gateway`. Helm manages GatewayClass and NginxProxy; the operator applies the Gateway with SSA (`platform-bootstrap`). The application does not own the Gateway.

## Authorization

Argo CD v3.5.6 uses a namespace-scoped in-cluster registration (`payment-demo`, `clusterResources: false`) with ServiceAccount authentication and strict RBAC-aware resource discovery.

- The `payment-demo` AppProject restricts source repository, destination and resource kinds. The default AppProject has no allowed sources or destinations.
- The Application Controller can manage Deployments, Services, HTTPRoutes and HPAs in `payment-demo`; Pod and ReplicaSet access is read-only. The Server has read-only workload access, including HPA and Pod logs.
- Both ServiceAccounts retain namespace-local management rights in `argocd`. Their broad ClusterRoleBindings have been removed.
- The `payment-observer` role permits reading the payment Application and AppProject. Anonymous access and UI exec are disabled; local admin login remains enabled.

## Application

The Python HTTP service runs two replicas with CPU request/limit 25m/150m and memory request/limit 32Mi/128Mi per container. Readiness and liveness probes use HTTP; containers run as UID 10001 with a read-only root filesystem and no mounted ServiceAccount token. Argo CD self-healing is enabled and pruning is disabled. The optional CPU HPA is disabled.

## Failure domains and test coverage

- Two etcd voters require both members for quorum. HAProxy is a single point of failure for API and HTTP traffic.
- HAProxy TCP checks verify transport reachability, not application responses. Backend failover is untested.
- A prior Weave Net incident affected cross-node Pod connectivity. Full recovery has not been demonstrated.
- The Argo CD tests cover the Controller and Server ServiceAccounts, not all components or workload/network isolation.
- Runtime HPA scaling, clean-cluster reconstruction and full disaster recovery remain untested.

[Experiment results](evidence/README.md) and [operational runbooks](runbooks/gateway-bootstrap.md) record the validation procedures and measurements.
