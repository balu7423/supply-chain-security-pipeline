# ADR 0001: Keyless signing with Sigstore instead of long-lived keys

Status: accepted

Context: Signing keys stored as CI secrets can leak and need rotation.

Decision: Use cosign keyless signing. GitHub's OIDC token is exchanged for a short-lived certificate, and the signature is recorded in the Rekor transparency log. The Kyverno policy pins the issuer and the exact workflow identity.

Consequences: No key management. Verification depends on public Sigstore services being reachable. Only images built by `ci.yml` on `main` are admitted.

Alternatives: KMS-backed keys (AWS KMS, Azure Key Vault). Better for private or air-gapped setups, and costs money. Planned as an optional extension.
