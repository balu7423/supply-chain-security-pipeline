#!/usr/bin/env bash
# Local demo: kind + Kyverno + signature policy. No cloud account needed.
# Usage: GITHUB_REPO=owner/repo ./scripts/demo.sh
set -euo pipefail
: "${GITHUB_REPO:?set GITHUB_REPO=owner/repo}"
REPO_LC="$(echo "$GITHUB_REPO" | tr '[:upper:]' '[:lower:]')"
cd "$(dirname "$0")/.."

# Isolate from the user's real kubeconfig so no other cluster (e.g. a work cluster) is ever touched.
export KUBECONFIG="${HOME}/.kube/supply-chain-kind.yaml"
kind get clusters | grep -qx supply-chain || kind create cluster --name supply-chain --kubeconfig "$KUBECONFIG"
kind export kubeconfig --name supply-chain --kubeconfig "$KUBECONFIG"
ctx="$(kubectl config current-context)"
if [ "$ctx" != "kind-supply-chain" ]; then
  echo "Refusing to continue: current context is '$ctx', expected 'kind-supply-chain'" >&2
  exit 1
fi
# Docker Desktop's DNS forwarder can time out on AAAA lookups, which breaks registry access from pods.
# Point CoreDNS of this demo cluster at public resolvers (override with DEMO_DNS="ip1 ip2").
DEMO_DNS="${DEMO_DNS:-1.1.1.1 8.8.8.8}"
kubectl -n kube-system get configmap coredns -o yaml \
  | sed "s#forward . /etc/resolv.conf#forward . ${DEMO_DNS}#" | kubectl apply -f -
kubectl -n kube-system rollout restart deployment coredns
kubectl -n kube-system rollout status deployment coredns --timeout=90s
helm repo add kyverno https://kyverno.github.io/kyverno/ >/dev/null
helm upgrade --install kyverno kyverno/kyverno --version 3.10.0 -n kyverno --create-namespace --wait
kubectl create namespace demo --dry-run=client -o yaml | kubectl apply -f -

for f in policies/*.yaml; do
  sed "s#__GITHUB_REPO__#${REPO_LC}#g" "$f" | kubectl apply -f -
done

echo ">> Unsigned image (expect DENY):"
kubectl -n demo run unsigned --image=nginx:1.27 || true

echo ">> Signed image from this repo (expect ALLOW):"
kubectl apply -f k8s/networkpolicy.yaml
sed -E "s#image: ghcr.io/example/signed-app:[^ ]+.*#image: ghcr.io/${REPO_LC}:latest#" k8s/deployment.yaml | kubectl apply -f -
