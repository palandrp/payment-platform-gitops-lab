# Gateway bootstrap validation — 2026-11-28

## Question and baseline

Can the shared Gateway configuration be captured reproducibly and its management aligned without changing the working Gateway specification? NGF 2.6.7, Gateway API v1.5.1 standard. The application route `payment-demo/mock-payment-api` was attached to the HTTP listener of `default/nginx-gateway` on port 80. The data-plane Service used NodePort 30080 and `externalTrafficPolicy: Cluster`.

## Helm reconciliation

The stored effective Helm policy was `Local`; both live NginxProxy and Service used `Cluster`. The corrected Helm values explicitly set `Cluster`. The only remaining render/live spec difference was `ipFamily: dual`, verified as a default in the installed v1alpha2 CRD. The normalized desired and live specs matched. A server-side Helm dry-run passed, then the same chart version was upgraded with `--no-hooks --wait --timeout 180s`. Helm release advanced from revision 1 to 2; the stored values, live NginxProxy and Service were verified. The mock payment API returned HTTP 200 before and after the change.

## SSA adoption and idempotency

- Helm render output was separated from diagnostics using `--output-dir` without `--show-only`.
- Server-side dry-run for the Gateway preserved spec and generation. Actual SSA and repeated SSA with `platform-bootstrap` also preserved both fields.
- The manager was present with operation `Apply` for the Gateway. Exclusive ownership was not claimed.
- The mock payment API returned HTTP 200 before adoption, after adoption and after reapplication. Gateway remained Programmed=True.

Observed results (operator-reported, sanitized):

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

See [Gateway bootstrap runbook](../runbooks/gateway-bootstrap.md) and [versioned configuration](../../infrastructure/gateway/). The experiments used the existing cluster and a direct, working NodePort path. Clean-cluster installation, every HAProxy backend, continuous availability, CNI recovery and production HA were not tested. No automated infrastructure reconciliation or tested disaster recovery is claimed. The external entry point is managed separately.
