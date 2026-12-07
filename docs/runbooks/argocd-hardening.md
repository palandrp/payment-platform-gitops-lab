# Argo CD hardening and recovery

Baseline: Argo CD v3.5.6, single application `payment-demo/mock-payment-api` on the local cluster. This configuration is maintained by the platform operator, outside the application's Argo CD reconciliation boundary.

## Current-state verification

From the repository root, with an administrator kubeconfig and `jq`:

```bash
bash infrastructure/argocd/check.sh kubethw
```

The check verifies configuration and effective permissions at steady state: two ready replicas without HPA, or ready replicas within the configured HPA range. It does not trigger reconciliation or test user login.

## Reapply on an equivalent installation

Recovery recipe; clean installation has not been tested. Install Argo CD v3.5.6, create `payment-demo` and apply `gitops/argocd-project.yaml` and `gitops/argocd-application.yaml`. Proceed with a healthy application, an active admin session and no additional Applications, ApplicationSets, cluster registrations or custom policies requiring preservation.

Back up the affected ConfigMaps, default AppProject, original ClusterRoleBindings and ClusterRoles outside Git. Review and merge any custom policies before patching.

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
# Revoke broad permissions after successful reconciliation.
kubectl delete clusterrolebinding argocd-application-controller argocd-server
kubectl -n argocd rollout restart sts/argocd-application-controller
kubectl -n argocd rollout status sts/argocd-application-controller --timeout=180s
kubectl -n argocd annotate application mock-payment-api argocd.argoproj.io/refresh=hard --overwrite
# Wait for a new reconciliation timestamp, no conditions, Synced / Healthy.
bash "$D/check.sh" kubethw
```

If authorization or reconciliation fails, restore the backed-up ClusterRoleBindings with the original roles, restore the changed configuration keys from private backups (including deleting newly added keys where needed), and remove only a newly created cluster registration if restoring the implicit local-cluster configuration. Restart the controller if necessary, then verify a fresh reconciliation and the payment endpoint. The original ClusterRoles and system discovery bindings remain in place.

Set the observer password interactively from an admin CLI session. Verify with `argocd account can-i` from an authenticated observer session and a real denied `argocd proj get default` request.

## Controlled recovery exercise

In a maintenance window without concurrent CI/CD or other applications, verify the payment endpoint and baseline Deployment UID, generation and spec. Scale `argocd-repo-server` from one replica to zero, wait for termination, request hard refresh, and observe `ComparisonError` and successful payment HTTP probes. Restore one replica on success or failure, wait for rollout, then request another hard refresh. Confirm a new reconciliation, no conditions, Synced / Healthy, unchanged Deployment UID/generation/spec and payment API health. See [observed evidence](../evidence/2026-11-29-argocd-hardening-recovery.md).

## Boundaries

The Controller and Server retain management permissions in `argocd`. Workload access is namespace-scoped. The controller can manage HPA in `payment-demo`; the server can read HPA. The AppProject permits this resource kind. The tests exclude other Argo CD components, workload admission, network isolation and full platform disaster recovery.
