# Secure Software Supply Chain Pipeline

A reference pipeline that builds a container image, scans it, signs it, and lets a Kubernetes cluster run it only if the signature is valid. It runs on GitHub's free tier and a local kind cluster, with no cloud account.

```
PR/push -> gitleaks -> tests + CodeQL -> Checkov (Dockerfile, k8s)
        -> build -> Trivy (fail on HIGH/CRITICAL)
        -> push to GHCR -> SBOM (SPDX) -> cosign sign + attest (keyless) -> SLSA provenance
cluster -> Kyverno verifyImages: only images signed by this repo's ci.yml on main are admitted
```

## Controls

| Stage | Tool | Purpose |
|---|---|---|
| Secrets | gitleaks | Block committed credentials |
| SAST | CodeQL | Find code-level vulnerabilities |
| IaC / Dockerfile | Checkov | Misconfiguration checks |
| Image vulnerabilities | Trivy | Gate on HIGH/CRITICAL |
| SBOM | Syft (anchore/sbom-action) | Inventory of dependencies |
| Signing | cosign keyless (Sigstore) | Prove who built the image |
| Provenance | GitHub build attestation (SLSA) | Prove how it was built |
| Admission | Kyverno | Enforce signatures in the cluster |

## Use it

1. Fork or copy this repo to your GitHub account and push to `main`. Actions builds and signs the image into GHCR.
2. Make the GHCR package public (or add an image pull secret), so the cluster can pull it.
3. Install `kind`, `helm`, `kubectl`, then run:
   ```
   GITHUB_REPO=<owner>/<repo> make demo
   ```
   The unsigned `nginx` pod is denied. The signed app is admitted.
4. Verify manually:
   ```
   cosign verify ghcr.io/<owner>/<repo>:latest \
     --certificate-identity-regexp '^https://github.com/<owner>/<repo>/' \
     --certificate-oidc-issuer https://token.actions.githubusercontent.com \
     --new-bundle-format=false
   ```
   CI signs with the classic signature layout (a `.sig` tag in the registry). With cosign 3.x, pass `--new-bundle-format=false` or verification reports "no matching signatures exist". The flag is deprecated, so a future version of this repo will move signing to the bundle format.

## What went wrong along the way

The build surfaced real problems (outdated toolchain CVEs, IaC findings, an action tag removal, a cosign format mismatch, a Kyverno API removal, DNS and architecture issues). Each is written up with symptom, diagnosis and fix in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Design notes

See [ADR 0001](docs/adr/0001-keyless-signing.md). Workflow permissions are least-privilege per job. Third-party actions use version tags. For stricter setups, pin them to commit SHAs (Dependabot can maintain these).

## Roadmap

- Optional push to AWS ECR via GitHub OIDC (no stored keys), and to Azure ACR via workload identity federation.
- Admission policy requiring an SBOM attestation.
