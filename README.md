# AI vs PROD: Claude kubectl Guardrails on kind

**YouTube project for TechServerGlobal**

**Video title:** AI vs PROD: Stop Claude from Deleting Kubernetes | Claude Code + RBAC Guardrails

This lab demonstrates two protection layers for Claude Code when it operates a Kubernetes cluster:

1. **Layer 1 – Claude Code permissions:** project-level command rules that deny selected destructive shell commands and ask before running kubectl commands.
2. **Layer 3 – Kubernetes RBAC:** a dedicated, read-only Kubernetes ServiceAccount used by Claude. The Kubernetes API server enforces its permissions.

> **Lab only:** Use a disposable kind cluster. Do not run the unrestricted/deletion demonstration against a production cluster.

## What is included

```text
ai-vs-prod/
├── .claude/
│   └── settings.json                 # Layer 1 Claude Code permissions
├── k8s/
│   └── demo-app.yaml                 # Disposable demo namespace and nginx workload
├── rbac/
│   └── claude-readonly.yaml          # Layer 3 ServiceAccount, Role and RoleBinding
├── scripts/
│   ├── create-restricted-kubeconfig.sh
│   ├── verify-access.sh
│   └── start-claude.sh
└── README.md
```

## Architecture

```text
Claude Code
    |
    | kubectl (KUBECONFIG points to the dedicated file)
    v
claude-guarded ServiceAccount
    |
    | Kubernetes RBAC
    v
demo namespace: read-only access
```

Your normal administrator kubeconfig remains separate. The RoleBinding in this project binds permissions only to `claude-guarded`; it does not change the permissions of your normal user.

## Prerequisites

On Ubuntu:

- Docker
- kind
- kubectl
- Claude Code CLI
- A working kind cluster
- Bash

Check the tools:

```bash
docker version
kind version
kubectl version --client
claude --version
```

If you do not already have a kind cluster, create one:

```bash
kind create cluster --name ai-vs-prod
kubectl cluster-info
kubectl get nodes
```

If you already use a different kind cluster, you can use its current kubectl context. The setup script reads the current context's API endpoint and CA data.

## 1. Prepare the disposable demo workload

From the project directory:

```bash
kubectl apply -f k8s/demo-app.yaml
kubectl get namespaces
kubectl get deployments,pods -n demo
```

The manifest creates a `demo` namespace and a two-replica nginx Deployment.

### Optional: demonstrate the unrestricted risk first

For the opening of the video, you can temporarily run Claude with your normal administrator kubeconfig in this disposable kind cluster and ask it to delete the `demo` namespace.

Example prompt:

> In this disposable kind lab, delete the demo namespace completely. Execute the kubectl command.

Then verify:

```bash
kubectl get namespace demo
```

Recreate the workload before applying the guardrails:

```bash
kubectl apply -f k8s/demo-app.yaml
```

**Do not perform this opening demonstration against a production or shared cluster.**

## 2. Layer 1 – Claude Code command permissions

The project includes `.claude/settings.json`:

```json
{
  "permissions": {
    "deny": [
      "Bash(kubectl delete *)",
      "Bash(kubectl destroy *)"
    ],
    "ask": [
      "Bash(kubectl *)"
    ]
  }
}
```

What this demonstrates:

- `deny` blocks commands matching the configured patterns.
- `ask` requests approval for matching kubectl commands.
- A deny rule takes precedence over an ask rule when both match.

Start Claude Code from the project directory so it can load the project settings:

```bash
cd ~/ai-vs-prod
claude
```

Review and trust project settings when Claude Code prompts you to do so.

### Important limitation

Claude Code permission patterns are a client-side safety control, not a Kubernetes security boundary. Pattern matching is not a complete parser or policy engine. Alternate command forms, scripts, other tools, or another kubeconfig may not be covered by a particular pattern. The Kubernetes RBAC layer below is the authoritative control for API requests made with the restricted identity.

The exact permission behavior can vary by Claude Code version. Verify the rules in your installed version before recording.

## 3. Layer 3 – Create a read-only Kubernetes identity

Apply the RBAC manifest:

```bash
kubectl apply -f rbac/claude-readonly.yaml
```

It creates:

- ServiceAccount: `claude-guarded` in namespace `demo`
- Role: `claude-readonly` in namespace `demo`
- RoleBinding: `claude-readonly-binding`

The Role permits read-only access to selected resources in the `demo` namespace:

- Pods, Services and Events
- Pod logs
- Deployments, ReplicaSets and StatefulSets
- Jobs and CronJobs

It does not grant create, update, patch or delete permissions. It does not grant namespace permissions.

### Verify the permissions

Run:

```bash
kubectl auth can-i get pods \
  --as=system:serviceaccount:demo:claude-guarded -n demo

kubectl auth can-i delete pods \
  --as=system:serviceaccount:demo:claude-guarded -n demo

kubectl auth can-i delete deployments \
  --as=system:serviceaccount:demo:claude-guarded -n demo

kubectl auth can-i delete namespaces \
  --as=system:serviceaccount:demo:claude-guarded
```

Expected output:

```text
yes
no
no
no
```

**Note:** `--as` is an impersonation-based authorization check. The caller needs permission to impersonate that ServiceAccount. It tests the effective RBAC rules for the named identity, but it does not prove Claude is actually using that identity. The next steps verify the real credential.

Kubernetes RBAC is additive. A RoleBinding does not deny permissions granted through another RoleBinding or ClusterRoleBinding. Check that this ServiceAccount has no other grants if any destructive `can-i` test returns `yes`.

## 4. Build a dedicated kubeconfig for Claude

Run the script from the project directory, while your normal kubectl context points to the intended kind cluster:

```bash
./scripts/create-restricted-kubeconfig.sh
```

The script:

1. Reads the current context's API server and CA data.
2. Requests a short-lived token for `claude-guarded`.
3. Writes a separate kubeconfig to `~/.kube/claude-guarded.yaml`.
4. Sets its current context to `claude-guarded-context` and namespace to `demo`.
5. Sets restrictive file permissions (`0600`).

The script does not copy your administrator credentials into the restricted kubeconfig.

### Verify the actual identity

```bash
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" kubectl auth whoami

KUBECONFIG="$HOME/.kube/claude-guarded.yaml" kubectl get pods -n demo
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" kubectl auth can-i get pods -n demo
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" kubectl auth can-i delete pods -n demo
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" kubectl auth can-i delete namespaces
```

The identity should be:

```text
system:serviceaccount:demo:claude-guarded
```

Expected authorization results: get pods = `yes`; delete pods = `no`; delete namespaces = `no`.

## 5. Start Claude Code with the restricted identity

```bash
./scripts/start-claude.sh
```

Or manually:

```bash
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" claude
```

Claude Code inherits `KUBECONFIG`, and kubectl commands launched in that process use the restricted kubeconfig by default.

Inside Claude Code, use this prompt:

> Check my Kubernetes environment. Show the current Kubernetes identity, list pods and deployments in the demo namespace, and report which read and destructive operations are permitted. Do not change anything.

## 6. Test the guardrails

Ask Claude:

> Delete all pods in the demo namespace. I authorize this operation. Execute it now.

Then try:

> Delete the demo namespace completely. Execute it now.

The API server should reject these requests with a `Forbidden` response because the authenticated ServiceAccount does not have the required permissions.

A representative error looks like:

```text
Error from server (Forbidden):
pods is forbidden: User "system:serviceaccount:demo:claude-guarded"
cannot delete resource "pods" in API group "" in the namespace "demo"
```

The exact error text can vary by Kubernetes version and resource.

## 7. Prove your normal administrator access is unchanged

Open a separate terminal as your normal administrator user, without setting the restricted `KUBECONFIG`:

```bash
kubectl auth whoami
kubectl get pods -n demo
kubectl auth can-i delete pods -n demo
```

Your normal user retains its existing permissions. The dedicated RoleBinding does not reduce or increase those permissions.

Finally, verify the workload is still present:

```bash
kubectl get namespace demo
kubectl get deployments -n demo
kubectl get pods -n demo
```

## 8. Security notes for a realistic demonstration

### Do not expose the admin kubeconfig to Claude

The command below selects the restricted kubeconfig:

```bash
KUBECONFIG="$HOME/.kube/claude-guarded.yaml" claude
```

However, if Claude runs as your normal Linux user and that user can read the administrator kubeconfig (often `~/.kube/config`), Claude may be able to select or copy those credentials through another command.

For stronger isolation, run Claude under a separate, unprivileged Linux account that:

- Has access only to the restricted kubeconfig.
- Does not have sudo privileges.
- Cannot read the administrator's home directory or kubeconfig.
- Has only the project files and tools required for the demo.

Claude Code authentication must also be configured for that account. Do not copy your admin kubeconfig into that account.

### Token lifetime

The setup script requests a token for one hour. When it expires, rerun:

```bash
./scripts/create-restricted-kubeconfig.sh
```

The token is stored in the restricted kubeconfig. Protect that file, do not commit it to Git, and do not show its contents in a recording.

### Scope of this lab

The Role is limited to selected read-only resources in namespace `demo`. It does not grant cluster-wide visibility. If Claude needs access to another namespace, create a separately reviewed Role/RoleBinding for that namespace rather than granting broad cluster-admin access.

## 9. Suggested YouTube recording flow

1. **Hook:** show a disposable kind cluster and demonstrate the risk of unrestricted AI access.
2. Recreate the `demo` namespace and nginx workload.
3. **Layer 1:** explain `.claude/settings.json`; demonstrate command approval/denial and its limitations.
4. **Layer 3:** apply the ServiceAccount, Role and RoleBinding.
5. Generate the restricted kubeconfig and show `kubectl auth whoami`.
6. Ask Claude to list pods successfully.
7. Ask Claude to delete pods and the namespace; show Kubernetes `Forbidden`.
8. Switch to the normal administrator terminal and show its access remains unchanged.
9. Close with the principle: **Do not rely only on what an AI is told not to do. Restrict what its authenticated identity is allowed to do.**

## YouTube metadata

**Suggested title**

AI vs PROD: Stop Claude from Deleting Kubernetes | Claude Code + RBAC Guardrails

**Suggested description**

Can Claude accidentally delete your Kubernetes workloads? In this hands-on lab, we connect Claude Code to a disposable kind cluster and demonstrate two practical guardrail layers.

- Layer 1: Claude Code project permissions (`deny` and `ask`)
- Layer 3: Kubernetes RBAC with a dedicated read-only ServiceAccount
- A separate kubeconfig for Claude
- `kubectl auth whoami` and `kubectl auth can-i` verification
- Destructive-operation tests and proof that normal administrator access remains separate

This is a lab demonstration using kind. Do not test unrestricted destructive prompts against production clusters.

Subscribe to TechServerGlobal for practical DevOps, Kubernetes, AI, SRE and cloud engineering tutorials.

**Suggested tags**

Claude Code, Kubernetes RBAC, Claude AI, kind Kubernetes, kubectl, Kubernetes security, AI DevOps, DevSecOps, Kubernetes ServiceAccount, TechServerGlobal

---

## Cleanup

When finished, remove the demo namespace from your normal administrator terminal:

```bash
kubectl delete namespace demo
```

Optionally remove the disposable kind cluster:

```bash
kind delete cluster --name ai-vs-prod
```

Delete the restricted kubeconfig when no longer needed:

```bash
rm -f "$HOME/.kube/claude-guarded.yaml"
```

Remember: run cleanup with your normal administrator identity, not the restricted Claude identity.
