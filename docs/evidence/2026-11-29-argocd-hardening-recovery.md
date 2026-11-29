# Argo CD hardening and controlled recovery — 2026-11-29

## Baseline and changes

Argo CD v3.5.6; the application started Synced / Healthy. The default AppProject allowed all sources, destinations and cluster resource kinds; it had no applications. The controller had broad cluster-wide access, and the server could read Secrets and modify Deployments outside its intended application-management scope.

The operator locked the default project, disabled anonymous access and UI exec, retained administrative login, and configured the limited `payment-observer` role. The local cluster registration was constrained to `payment-demo` with `clusterResources: false` and no static token. Namespace Roles and RoleBindings replaced the broad controller and server ClusterRoleBindings. RBAC-aware resource discovery was set to `strict`; the Application Controller was restarted to rebuild its cache. Fresh reconciliation and payment endpoint checks passed.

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

The full post-change authorization matrix passed. Controller cache rebuild, fresh reconciliation, rollout status and the payment smoke test passed.

## AppProject and authenticated user authorization

- Manual Deployment replica drift (2 to 1) was corrected by automated self-healing in **26 seconds observed**; rollout succeeded.
- Temporary Applications referencing a disallowed repository, an unauthorized destination or the locked default project received `InvalidSpecError`. All temporary Applications were removed.
- A real authenticated `payment-observer` session could read the payment Application and project. All 14 `account can-i` checks matched expectations: 2 allowed and 12 denied. Denials included sync, update, delete, override, logs, exec, and cluster/repository management.
- An actual request to read the default project returned gRPC `PermissionDenied`.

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

Probe samples do not establish uninterrupted availability between requests. The measured timings are single lab observations, not SLA/RTO guarantees. This is component recovery, not full disaster recovery. AppProject resource-kind rejection was not separately induced. The tests do not establish total isolation of Argo CD, and no clean-cluster reconstruction was performed. Runtime HPA remains deferred.
