#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="demo"
SERVICE_ACCOUNT="claude-guarded"
CONTEXT_NAME="claude-guarded-context"
CLUSTER_NAME="kind-claude-guarded"
USER_NAME="claude-guarded"
OUTPUT="${HOME}/.kube/claude-guarded.yaml"
TOKEN_DURATION="${TOKEN_DURATION:-1h}"

command -v kubectl >/dev/null 2>&1 || {
  echo "ERROR: kubectl is not installed or not in PATH." >&2
  exit 1
}

CURRENT_CONTEXT="$(kubectl config current-context 2>/dev/null || true)"
if [[ -z "${CURRENT_CONTEXT}" ]]; then
  echo "ERROR: No current kubectl context. Select your intended kind context first." >&2
  exit 1
fi

SERVER="$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')"
CA_DATA="$(kubectl config view --minify --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')"

if [[ -z "${SERVER}" || -z "${CA_DATA}" ]]; then
  echo "ERROR: Could not read the current cluster API server or embedded CA data." >&2
  echo "This script expects the current context to have certificate-authority-data." >&2
  exit 1
fi

echo "Checking that ServiceAccount ${SERVICE_ACCOUNT} exists in ${NAMESPACE}..."
kubectl get serviceaccount "${SERVICE_ACCOUNT}" -n "${NAMESPACE}" >/dev/null

echo "Requesting a short-lived token (${TOKEN_DURATION})..."
TOKEN="$(kubectl create token "${SERVICE_ACCOUNT}" -n "${NAMESPACE}" --duration="${TOKEN_DURATION}")"
if [[ -z "${TOKEN}" ]]; then
  echo "ERROR: Kubernetes returned an empty token." >&2
  exit 1
fi

mkdir -p "${HOME}/.kube"
chmod 700 "${HOME}/.kube"
umask 077
rm -f "${OUTPUT}"

kubectl --kubeconfig="${OUTPUT}" config set-cluster "${CLUSTER_NAME}" \
  --server="${SERVER}" >/dev/null

kubectl --kubeconfig="${OUTPUT}" config set \
  "clusters.${CLUSTER_NAME}.certificate-authority-data" "${CA_DATA}" >/dev/null

kubectl --kubeconfig="${OUTPUT}" config set-credentials "${USER_NAME}" \
  --token="${TOKEN}" >/dev/null

kubectl --kubeconfig="${OUTPUT}" config set-context "${CONTEXT_NAME}" \
  --cluster="${CLUSTER_NAME}" \
  --user="${USER_NAME}" \
  --namespace="${NAMESPACE}" >/dev/null

kubectl --kubeconfig="${OUTPUT}" config use-context "${CONTEXT_NAME}" >/dev/null
chmod 600 "${OUTPUT}"

unset TOKEN

echo
echo "Created restricted kubeconfig: ${OUTPUT}"
echo "Source kubectl context: ${CURRENT_CONTEXT}"
echo "Target identity: system:serviceaccount:${NAMESPACE}:${SERVICE_ACCOUNT}"
echo
echo "Verify it with:"
echo "  KUBECONFIG=\"${OUTPUT}\" kubectl auth whoami"
echo "  KUBECONFIG=\"${OUTPUT}\" kubectl auth can-i get pods -n ${NAMESPACE}"
echo "  KUBECONFIG=\"${OUTPUT}\" kubectl auth can-i delete pods -n ${NAMESPACE}"
echo
echo "Protect this file. It contains a bearer token; do not commit or publish it."
