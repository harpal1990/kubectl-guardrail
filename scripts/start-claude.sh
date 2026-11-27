#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KCFG="${HOME}/.kube/claude-guarded.yaml"

if [[ ! -f "${KCFG}" ]]; then
  echo "Restricted kubeconfig not found: ${KCFG}" >&2
  echo "Run ${PROJECT_DIR}/scripts/create-restricted-kubeconfig.sh first." >&2
  exit 1
fi

if ! command -v claude >/dev/null 2>&1; then
  echo "ERROR: Claude Code CLI is not in PATH." >&2
  exit 1
fi

cd "${PROJECT_DIR}"
export KUBECONFIG="${KCFG}"

echo "Starting Claude Code with restricted kubeconfig:"
echo "  ${KCFG}"
echo "Verify identity inside Claude's terminal with: kubectl auth whoami"
exec claude
