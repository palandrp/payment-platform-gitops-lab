# Argo CD hardening and recovery

Baseline: Argo CD v3.5.6, single application `payment-demo/mock-payment-api` on the local cluster. This configuration is maintained by the platform operator, outside the application's Argo CD reconciliation boundary.

## Current-state verification

From the repository root, with an administrator kubeconfig and `jq`:

```bash
bash infrastructure/argocd/check.sh kubernetes-the-hard-way
```

This is a read-only baseline check; it does not trigger a fresh reconciliation or test user login. Its HPA and replica assertions describe B6.3, before runtime autoscaling is introduced.

## Reapply on an equivalent installation

The following is a staged recovery recipe, not a demonstrated clean-install test. Install the pinned upstream Argo CD release, create `payment-demo`, and apply the existing `gitops/argocd-project.yaml` and `gitops/argocd-application.yaml` as appropriate. Confirm the application is healthy, no other applications or ApplicationSets depend on the instance, and no additional cluster registrations or custom policies need preservation. Keep a working administrator session.

Before changing anything, privately back up the affected ConfigMaps, default AppProject, both original ClusterRoleBindings and ClusterRoles. Do not commit backup files. Review all patches and merge with any existing custom policies instead of blindly replacing them.

```bash
D=infrastructure/argocd
kubectl -n argocd patch appproject default --type=merge --patch-file="$D/default-project-patch.json" --dry-run=server
kubectl -n argocd patch cm argocd-cm --type=merge --patch-file="$D/argocd-cm-patch.json" --dry-run=server
kubectl -n argocd patch cm argocd-rbac-cm --type=merge --patch-file="$D/argocd-rbac-cm-patch.json" --dry-run=server
kubectl apply --server-side --field-manager=platform-bootstrap --dry-run=server -f "$D/payment-rbac.yaml"
```

Apply the three reviewed patches (remove `--dry-run=server`) and the namespace RBAC. If the local cluster registration does not already exist and no other registration conflicts, create it:

```bash
kubectl apply --server-side --field-manager=platform-bootstrap -f "$D/payment-rbac.yaml"
kubectl create --dry-run=server -f "$D/cluster-scope.yaml"
kubectl create -f "$D/cluster-scope.yaml"
```

The cluster Secret contains scope metadata only, with no bearer token or credentials. The built-in in-cluster ServiceAccount authentication is retained. Verify a fresh hard refresh succeeds before revoking the two original bindings. If the registration already exists, inspect its configuration privately rather than overwriting credentials.

```bash
kubectl -n argocd annotate application mock-payment-api argocd.argoproj.io/refresh=hard --overwrite
# Wait for a new reconciliation timestamp, no conditions, Synced / Healthy.
# ONLY after the preconditions and backups have been verified:
kubectl delete clusterrolebinding argocd-application-controller argocd-server
kubectl -n argocd rollout restart sts/argocd-application-controller
kubectl -n argocd rollout status sts/argocd-application-controller --timeout=180s
kubectl -n argocd annotate application mock-payment-api argocd.argoproj.io/refresh=hard --overwrite
# Wait for a new reconciliation timestamp, no conditions, Synced / Healthy.
bash "$D/check.sh" kubernetes-the-hard-way
```

If authorization or reconciliation fails, restore the backed-up ClusterRoleBindings with the original roles, restore the changed configuration keys from private backups (including deleting newly added keys where needed), and remove only a newly created cluster registration if restoring the implicit local-cluster configuration. Restart the controller if necessary, then verify a fresh reconciliation and the payment endpoint. The original ClusterRoles are intentionally retained. Do not delete system discovery bindings.

Set the observer password interactively using an administrator Argo CD CLI session; never store passwords or tokens in Git. Verify with `argocd account can-i` from an authenticated observer session and a real denied `argocd proj get default` request.

## Controlled recovery exercise

In a maintenance window without concurrent CI/CD or other applications, verify the payment endpoint and baseline Deployment UID, generation and spec. Scale `argocd-repo-server` from one replica to zero, wait for termination, request hard refresh, and observe `ComparisonError` and successful payment HTTP probes. Restore one replica even on failure, wait for rollout, then request another hard refresh. Confirm a new reconciliation, no conditions, Synced / Healthy, unchanged Deployment UID/generation/spec and payment API health. Do not leave the component scaled down. See [observed evidence](../evidence/2026-11-29-argocd-hardening-recovery.md).

## Boundaries

The tested reduction applies to the Application Controller and Server ServiceAccounts. Their namespace-local management permissions in `argocd` remain. Other Argo CD components, workload admission, network isolation and full platform disaster recovery are not covered by this exercise. AppProject controls are not a substitute for Kubernetes RBAC. The HPA extension requires a subsequent explicit permissions change.
