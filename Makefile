.PHONY: test build scan demo clean
IMAGE ?= signed-app:local

test:
	cd app && go vet ./... && go test ./...
build:
	docker build -t $(IMAGE) .
scan: build
	trivy image --severity HIGH,CRITICAL --ignore-unfixed $(IMAGE)
demo:
	./scripts/demo.sh
clean:
	kind delete cluster --name supply-chain --kubeconfig $(HOME)/.kube/supply-chain-kind.yaml
	rm -f $(HOME)/.kube/supply-chain-kind.yaml
