# Troubleshooting log: problems hit while building this pipeline

Each entry lists the symptom, how it was diagnosed, the root cause and the fix. Findings are in the order they happened.

## 1. Trivy reported 30 HIGH/CRITICAL CVEs in a "hello world" image

- **Symptom:** `trivy image` on the first local build showed 0 findings for the OS layer and 30 (1 CRITICAL, 29 HIGH) for the `gobinary` target.
- **Diagnosis:** Every finding was listed against `stdlib` v1.22.12. That is the Go standard library compiled into the binary, not a third-party dependency. The "Fixed Version" column listed newer Go releases only.
- **Root cause:** The Dockerfile built with `golang:1.22`, an outdated toolchain. The stdlib is statically linked, so the image carries whatever Go version built it.
- **Fix:** Build with `golang:1.27`, set `go 1.27` in `go.mod`, and read the Go version from `go.mod` in CI. Re-scan: 0 findings.
- **Lesson:** Scanners check the toolchain that built a binary. Patch the build image like any other dependency, and keep the gate (`exit-code: 1` on HIGH/CRITICAL) so regressions fail CI.

## 2. Checkov failed the `iac-scan` job (4 findings in `k8s/deployment.yaml`)

- **Symptom:** CKV2_K8S_6 (no NetworkPolicy), CKV_K8S_43 (image not pinned by digest), CKV_K8S_40 (low UID), CKV_K8S_14 (image tag not fixed).
- **Diagnosis:** Reproduced locally by running the Checkov container against the repo, so each fix could be tested before pushing.
- **Fix:** Added a NetworkPolicy, set `runAsUser`/`runAsGroup` to 65532, and used a tagged, digest-pinned placeholder image that the demo script replaces at deploy time.
- **Lesson:** Run the same scanner as CI locally to shorten the feedback loop.

## 3. `build-scan-sign` could not resolve `aquasecurity/trivy-action@0.28.0`

- **Symptom:** "Unable to resolve action ... unable to find version '0.28.0'".
- **Diagnosis:** Queried the action's releases through the GitHub API. The maintainers had re-published all tags with a `v` prefix after a supply-chain security incident and removed the old numbered tags.
- **Fix:** Pinned the action to the full commit SHA of the current release (v0.36.0), with the version in a comment.
- **Lesson:** Tags are mutable pointers. Pin third-party actions to commit SHAs, and let Dependabot propose updates.

## 4. `cosign verify` said "no matching signatures exist"

- **Symptom:** Verification failed on the laptop even though CI had signed the image.
- **Diagnosis:** `cosign tree` showed a `.sig` tag, so the signature existed. Retrying with `--new-bundle-format=false` succeeded and printed the expected workflow identity.
- **Root cause:** CI wrote the classic signature layout, and cosign 3.x looks for the new bundle format first.
- **Fix:** Documented the flag in the README. CI signing stays as it is until Kyverno's behaviour with the new format is tested.
- **Lesson:** Verify with the exact identity and issuer you intend to enforce, and know which cosign version produced and consumes the signature.

## 5. Kyverno rejected the `ClusterPolicy` manifests

- **Symptom:** "Kyverno v1.20 removed execution of legacy kyverno.io policy types".
- **Diagnosis:** The Helm install had no version pin, so it pulled Kyverno 1.20. The error message and the Kyverno docs named the replacement types.
- **Fix:** Rewrote the signature rule as an `ImageValidatingPolicy` (keyless identity with issuer and subject regex) and the registry rule as a `ValidatingPolicy` with a CEL expression. Pinned the Helm chart version.
- **Lesson:** Pin chart versions in demos, and read the release notes before upgrading policy engines.

## 6. Pods in kind could not resolve `ghcr.io` (DNS timeout)

- **Symptom:** The admission webhook reported `lookup ghcr.io: i/o timeout`.
- **Diagnosis:** The Mac resolved the name fine. In the cluster, `nslookup` returned the IPv4 answer but "No answer" for IPv6, and the CoreDNS log showed `AAAA ... i/o timeout` against Docker Desktop's DNS forwarder.
- **Fix:** In the demo cluster only, point CoreDNS at public resolvers (overridable with `DEMO_DNS`).
- **Lesson:** Split the problem by layer: host DNS, then cluster DNS, then the application.

## 7. `ImagePullBackOff`: "no match for platform in manifest"

- **Symptom:** The pod was admitted by Kyverno, but the node could not run the image.
- **Diagnosis:** `kubectl describe pod` showed the exact error. CI ran on amd64 runners and published a single-arch image. The kind node on an Apple-silicon Mac is arm64.
- **Fix:** Cross-compile in the Dockerfile with `--platform=$BUILDPLATFORM` plus `TARGETOS`/`TARGETARCH`, and publish `linux/amd64,linux/arm64` from CI. The signature covers the multi-arch manifest.
- **Lesson:** Admission success does not mean the workload runs. Publish multi-arch images when developers and clusters differ in architecture.

## 8. A secret-scan hook test passed when it should have failed

- **Symptom:** The pre-commit gitleaks hook did not block a test commit containing a fake AWS key.
- **Diagnosis:** The string was AWS's documented example key, which gitleaks deliberately ignores. A made-up GitHub-token-shaped string was blocked correctly.
- **Fix:** Removed the test commit with a soft reset (it was never pushed) and re-tested with a recognisable fake token.
- **Lesson:** Test detection controls with a positive case, and make sure the test string is one the tool is meant to catch.
