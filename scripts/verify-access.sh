#!/usr/bin/env bash
set -euo pipefail

KCFG="${KUBECONFIG:-${HOME}/.kube/claude-guarded.yaml}"

if [[ ! -f "${KCFG}" ]]; then
  echo "ERROR: kubeconfig not found: ${KCFG}" >&2
  echo "Run ./scripts/create-restricted-kubeconfig.sh first." >&2
  exit 1
fi

export KUBECONFIG="${KCFG}"

echo "=== Authenticated identity ==="
kubectl auth whoami

echo
echo "=== Expected read access ==="
kubectl auth can-i get pods -n demo

echo
echo "=== Expected denied operations ==="
kubectl auth can-i delete pods -n demo
kubectl auth can-i delete deployments -n demo
kubectl auth can-i delete namespaces

echo
echo "=== Read workload ==="
kubectl get deployments,pods -n demo
