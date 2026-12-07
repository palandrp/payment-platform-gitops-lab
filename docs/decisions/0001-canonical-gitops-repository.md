# ADR-0001: GitLab as the canonical GitOps repository

Date: 2026-10-29

Status: Accepted

## Context

GitLab provides CI, the container registry and the Git endpoint consumed by Argo CD. GitHub provides a public mirror.

## Decision

GitLab owns the source, pipeline, Helm values and desired-state history. GitHub receives a one-way push mirror and is not a deployment source. CI publishes images tagged with the full source commit SHA and commits the promoted reference to Git; Argo CD pulls and reconciles that revision. CI receives no Kubernetes credentials.

## Consequences

Both repositories share the same public history. Credentials, kubeconfigs, private inventories and snapshots must remain outside Git. Promotion requires GitLab registry access and permission to push the desired-state commit.

[Delivery validation](../evidence/2026-11-17-gitops-validation.md).
