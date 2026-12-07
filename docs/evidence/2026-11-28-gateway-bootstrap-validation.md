# Gateway bootstrap validation — 2026-11-28

## Baseline

NGF 2.6.7, Gateway API v1.5.1 standard. The application route `payment-demo/mock-payment-api` was attached to the HTTP listener of `default/nginx-gateway` on port 80. The data-plane Service used NodePort 30080 and `externalTrafficPolicy: Cluster`.

## Helm reconciliation

The stored effective Helm policy was `Local`; both live NginxProxy and Service used `Cluster`. The corrected Helm values explicitly set `Cluster`. The only remaining render/live spec difference was `ipFamily: dual`, verified as a default in the installed v1alpha2 CRD. The normalized desired and live specs matched. A server-side Helm dry-run passed, then the same chart version was upgraded with `--no-hooks --wait --timeout 180s`. Helm release advanced from revision 1 to 2; the stored values, live NginxProxy and Service were verified. The mock payment API returned HTTP 200 before and after the change.

## SSA adoption and idempotency

- Helm render output was separated from diagnostics using `--output-dir` without `--show-only`.
- Server-side dry-run for the Gateway preserved spec and generation. Actual SSA and repeated SSA with `platform-bootstrap` also preserved both fields.
- `managedFields` contained `platform-bootstrap` with operation `Apply`; other managers may co-own fields.
- The mock payment API returned HTTP 200 before adoption, after adoption and after reapplication. Gateway remained Programmed=True.

Selected command output:

```text
NginxProxy semantic equivalence: PASS
Helm dry-run: PASS
STATUS: deployed
REVISION: 2
NginxProxy reconciliation: PASS
mock-payment-api: HTTP 200
HELM RECONCILIATION: PASS
gateway/nginx-gateway: idempotency PASS
DECLARATIVE ADOPTION & IDEMPOTENCY: PASS
```

## Reproduction and limitations

[Runbook](../runbooks/gateway-bootstrap.md) · [Configuration](../../infrastructure/gateway/). Tests used a direct NodePort path on the existing cluster. Clean installation, HAProxy backend failover and continuous availability were not measured.
