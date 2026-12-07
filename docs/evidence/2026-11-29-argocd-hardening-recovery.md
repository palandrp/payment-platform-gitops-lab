# Argo CD hardening and controlled recovery — 2026-11-29

## Baseline and changes

Argo CD v3.5.6; the application started Synced / Healthy. The default AppProject allowed all sources, destinations and cluster resource kinds; it had no applications. The controller had broad cluster-wide access, and the server could read Secrets and modify Deployments outside its intended application-management scope.

Changes: locked default AppProject, disabled anonymous access and UI exec, retained admin login, and added `payment-observer`. The local cluster registration was constrained to `payment-demo` with `clusterResources: false` and no static token. Namespace Roles and RoleBindings replaced the broad controller and server ClusterRoleBindings. RBAC-aware resource discovery was set to `strict`; the Application Controller was restarted to rebuild its cache. Fresh reconciliation and payment endpoint checks passed.

Configuration: [platform manifests](../../infrastructure/argocd/) and [runbook](../runbooks/argocd-hardening.md).

## Kubernetes authorization

| Tested permission | Before | After |
| --- | --- | --- |
| Controller: create/patch/delete Deployments in payment-demo | Allow | Allow |
| Controller: create Deployment in kube-system | Allow | Deny |
| Controller: get Secrets in payment-demo and kube-system | Allow | Deny |
| Controller: create ClusterRoleBinding / CRD | Allow | Deny |
| Server: patch/delete Deployment in payment-demo | Allow | Deny |
| Server: get Secrets in kube-system | Allow | Deny |
| Server: get application Pod logs | Not measured | Allow |

All post-change authorization checks passed. Controller restart rebuilt the cache; fresh reconciliation, rollout and HTTP probe succeeded.

## AppProject and authenticated user authorization

- Manual Deployment replica drift (2 to 1) was corrected by automated self-healing in **26 seconds observed**; rollout succeeded.
- Temporary Applications referencing a disallowed repository, an unauthorized destination or the locked default project received `InvalidSpecError`. All temporary Applications were removed.
- An authenticated `payment-observer` session could read the payment Application and project. All 14 `account can-i` checks matched expectations: 2 allowed and 12 denied. Denials included sync, update, delete, override, logs, exec, and cluster/repository management.
- A request to read the default project returned gRPC `PermissionDenied`.

## Repository Server failure and recovery

Hypothesis: existing payment traffic remains functional when manifest generation is unavailable; reconciliation can resume after restoring Repo Server.

| Observation | Result |
| --- | --- |
| Induced failure | Repo Server scaled 1 to 0; hard refresh requested |
| Detection | ComparisonError / gRPC Unavailable (connection refused), 6 seconds observed after refresh |
| During failure | 3 successful HTTP probe samples; 2/2 application replicas |
| Restoration | Repo Server scaled to 1; rollout succeeded |
| Reconciliation recovery | 54 seconds observed from restoration start through fresh reconciliation |
| Final state | Synced / Healthy; Deployment 2/2 |
| Deployment UID, generation and spec | Unchanged from baseline |
| Manual application Sync | Not required |

## Limitations

The timings are single-run measurements; HTTP probes are discrete samples. Coverage excludes full disaster recovery, clean-cluster reconstruction, AppProject resource-kind rejection and isolation of other Argo CD components. Runtime HPA was not tested.
