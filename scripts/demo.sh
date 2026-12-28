#!/usr/bin/env bash
# Local demo: kind + Kyverno + signature policy. No cloud account needed.
# Usage: GITHUB_REPO=owner/repo ./scripts/demo.sh
set -euo pipefail
: "${GITHUB_REPO:?set GITHUB_REPO=owner/repo}"
REPO_LC="$(echo "$GITHUB_REPO" | tr '[:upper:]' '[:lower:]')"
cd "$(dirname "$0")/.."

kind get clusters | grep -qx supply-chain || kind create cluster --name supply-chain
helm repo add kyverno https://kyverno.github.io/kyverno/ >/dev/null
helm upgrade --install kyverno kyverno/kyverno -n kyverno --create-namespace --wait
kubectl create namespace demo --dry-run=client -o yaml | kubectl apply -f -

for f in policies/*.yaml; do
  sed "s#__GITHUB_REPO__#${REPO_LC}#g" "$f" | kubectl apply -f -
done

echo ">> Unsigned image (expect DENY):"
kubectl -n demo run unsigned --image=nginx:1.27 || true

echo ">> Signed image from this repo (expect ALLOW):"
kubectl apply -f k8s/networkpolicy.yaml
sed -E "s#image: ghcr.io/example/signed-app:[^ ]+.*#image: ghcr.io/${REPO_LC}:latest#" k8s/deployment.yaml | kubectl apply -f -
