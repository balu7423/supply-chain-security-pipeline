# Command reference

Commands used while building and testing this project, in the order they were needed. Replace `<owner>/<repo>` with your own (here: `balu7423/supply-chain-security-pipeline`).

## 1. Tools

```bash
brew install kind cosign trivy gitleaks      # helm, kubectl, docker, go, git were already installed
kind version; cosign version; trivy --version; gitleaks version
```

## 2. Build and test locally

```bash
(cd app && go vet ./... && go test ./...)    # unit test
docker build -t signed-app:local .           # build the image
docker build --no-cache -t signed-app:local . # rebuild without cache (after changing the base image)
docker build --platform linux/arm64 -t signed-app:arm64 .   # test a specific architecture
docker build --platform linux/amd64 -t signed-app:amd64 .
docker inspect signed-app:arm64 --format '{{.Architecture}}'
```

Run the container and check it:

```bash
docker run -d --rm --name sca -p 8080:8080 signed-app:local
curl -s localhost:8080/healthz; echo                     # expect: ok
docker inspect sca --format '{{.Config.User}}'           # expect: 65532:65532 (non-root)
docker stop sca
```

## 3. Security scans (local)

```bash
trivy image --severity HIGH,CRITICAL --ignore-unfixed signed-app:local   # image CVEs (same gate as CI)
trivy config . --severity HIGH,CRITICAL                                  # Dockerfile and manifest misconfigurations

# Checkov, as CI runs it
docker run --rm -v "$PWD":/src bridgecrew/checkov -d /src \
  --framework dockerfile,kubernetes --quiet --compact

gitleaks dir . --no-banner      # scan files in the working tree
gitleaks git . --no-banner      # scan git history
```

## 4. Git

```bash
git init -b main
git config user.email "<id>+<username>@users.noreply.github.com"   # private GitHub address, set per repo
git add -A
git status --short              # read this list before every commit
git commit -m "message"
git log -1 --format='%an <%ae>' # check which name and email will become public
git remote add origin https://github.com/<owner>/<repo>.git
git push -u origin main
git log --oneline -3
```

Undo a local commit that has not been pushed, and keep the changes:

```bash
git reset --soft HEAD~1
git reset -q <file>             # unstage a file
```

## 5. Secret-scanning hook (runs on every `git commit`)

```bash
cat > .git/hooks/pre-commit <<'EOF'
#!/usr/bin/env bash
gitleaks git --pre-commit --staged --redact --no-banner
EOF
chmod +x .git/hooks/pre-commit
```

Test it with a randomly generated GitHub-token-shaped string (not a real token; it is generated at run time so no secret-like text is stored in this file; AWS's documented example key is deliberately ignored by gitleaks, so it does not work as a test):

```bash
printf 'token = "ghp_%s"\n' "$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 36)" > test-secret.txt
git add test-secret.txt
git commit -m "test"            # expect: blocked, "leaks found: 1"
git reset -q test-secret.txt && rm test-secret.txt
```

Bypass once, only for a known false positive: `git commit --no-verify`.

## 6. Verify the signed image (cosign 3.x)

```bash
cosign tree ghcr.io/<owner>/<repo>:latest      # list signatures and attestations

cosign verify ghcr.io/<owner>/<repo>:latest \
  --certificate-identity-regexp '^https://github.com/<owner>/<repo>/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --new-bundle-format=false

cosign verify-attestation --type spdxjson ghcr.io/<owner>/<repo>:latest \
  --certificate-identity-regexp '^https://github.com/<owner>/<repo>/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --new-bundle-format=false > /dev/null && echo SBOM-ATTESTATION-OK

docker buildx imagetools inspect ghcr.io/<owner>/<repo>:latest   # list platforms (amd64, arm64)
```

## 7. Local Kubernetes demo (kind + Kyverno)

The script uses its own kubeconfig (`~/.kube/supply-chain-kind.yaml`), so it does not use or change your default kubeconfig.

```bash
GITHUB_REPO=<owner>/<repo> make demo     # create cluster, install Kyverno, apply policies, run deny/allow tests
make clean                               # delete the cluster and its kubeconfig file
```

Inspect the demo cluster:

```bash
export KUBECONFIG=$HOME/.kube/supply-chain-kind.yaml
kubectl config current-context                       # expect: kind-supply-chain
kubectl get imagevalidatingpolicy,validatingpolicy
kubectl -n demo get pods
kubectl -n demo run unsigned --image=nginx:1.27      # expect: denied by policy
kubectl -n demo describe pod -l app=signed-app | sed -n '/Events:/,$p'
kubectl -n demo get pod -l app=signed-app -o jsonpath='{.items[0].spec.containers[0].image}'; echo   # shows the pinned digest
kubectl -n demo delete deployment signed-app         # recreate the pod to pull a new image
unset KUBECONFIG                                     # back to your normal kubeconfig
```

DNS troubleshooting inside the cluster:

```bash
kubectl -n kube-system get pods -l k8s-app=kube-dns
kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}'; echo
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=20
kubectl run dnstest --rm -it --restart=Never --image=busybox:1.36 -- nslookup ghcr.io
```

Host DNS check: `nslookup ghcr.io`, `curl -sI https://ghcr.io/v2/ | head -3`, `scutil --dns | grep -E "nameserver|domain" | head`.

## 8. Looking up current versions (GitHub API)

```bash
curl -s https://api.github.com/repos/<action-owner>/<action>/releases/latest | grep -m1 '"tag_name"'
curl -s https://api.github.com/repos/<action-owner>/<action>/git/ref/tags/<tag>    # commit SHA (annotated tags need one more lookup:
curl -s https://api.github.com/repos/<action-owner>/<action>/git/tags/<sha>        #  the "object.sha" of type commit)
```

## 9. GitHub access (token)

Use a fine-grained token limited to this one repo: Contents (read and write), Workflows (read and write), Metadata (read). A classic token's `workflow` scope forces the full `repo` scope, so it is broader than needed. Never store a token in a file in the repo. Delete it when you are done.
