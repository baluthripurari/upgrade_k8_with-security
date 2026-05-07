# Apache Karaf Helm Chart — Complete Guide

## Architecture Overview

```
EKS Cluster
└── Namespace: karaf-ns
    ├── Deployment (2 replicas, spread across AZs)
    │   └── Pod
    │       ├── initContainer: init-permissions (makes script executable)
    │       └── Container: karaf (Rocky Linux 9 + JRE-11 + Karaf 4.2.16)
    ├── CronJob (every 1 minute)
    │   └── Job → Pod (fresh each run)
    │       ├── initContainer: init-script
    │       └── Container: cron-printer (runs cron-script.sh)
    ├── Service (ClusterIP)
    ├── ServiceAccount (dedicated, no token mount)
    ├── ConfigMap (app config + cron script)
    ├── NetworkPolicy (default-deny + explicit allow)
    ├── PodDisruptionBudget (minAvailable: 1)
    └── HorizontalPodAutoscaler (2-5 replicas, CPU/Memory)
```

---

## Step 1: Build & Push Docker Image

```bash
# Authenticate to ECR
aws ecr get-login-password --region <region> | \
  docker login --username AWS \
  --password-stdin <account-id>.dkr.ecr.<region>.amazonaws.com

# Create ECR repo (once)
aws ecr create-repository --repository-name karaf-app --region <region>

# Build the image
docker build -t karaf-app:4.2.16 .

# Tag for ECR
docker tag karaf-app:4.2.16 \
  <account-id>.dkr.ecr.<region>.amazonaws.com/karaf-app:4.2.16

# Push to ECR
docker push <account-id>.dkr.ecr.<region>.amazonaws.com/karaf-app:4.2.16
```

---

## Step 2: Update EKS Kubeconfig

```bash
# Point kubectl at your EKS cluster
aws eks update-kubeconfig --name <cluster-name> --region <region>

# Verify connection
kubectl get nodes
```

---

## Step 3: Create Namespace

```bash
# WHY dedicated namespace: Isolates resources. NetworkPolicies,
# RBAC, and resource quotas can be scoped per namespace.
kubectl create namespace karaf-ns

# Label the namespace (required for NetworkPolicy namespaceSelector)
kubectl label namespace karaf-ns kubernetes.io/metadata.name=karaf-ns
```

---

## Step 4: Validate Chart (Dry Run First — ALWAYS)

```bash
# Lint: checks YAML syntax and Helm best practices
helm lint ./karaf-chart

# Template: renders all templates, lets you review before applying
# WHY: Catch template errors before touching the cluster
helm template karaf-release ./karaf-chart \
  --namespace karaf-ns \
  --set image.repository=<account-id>.dkr.ecr.<region>.amazonaws.com/karaf-app \
  --set image.tag=4.2.16

# Dry run: goes to K8s API, validates manifests, does NOT apply
# WHY: Catches issues that lint misses (e.g., invalid resource types for your K8s version)
helm install karaf-release ./karaf-chart \
  --namespace karaf-ns \
  --set image.repository=<account-id>.dkr.ecr.<region>.amazonaws.com/karaf-app \
  --set image.tag=4.2.16 \
  --dry-run
```

---

## Step 5: Deploy with `helm install`

```bash
helm install karaf-release ./karaf-chart \
  --namespace karaf-ns \
  --set image.repository=<account-id>.dkr.ecr.<region>.amazonaws.com/karaf-app \
  --set image.tag=4.2.16 \
  --set replicaCount=2 \
  --set config.APP_ENV=production \
  --wait \        # Wait until all pods are Ready before returning
  --timeout 5m    # Fail if not ready in 5 minutes
```

**What each flag does:**
| Flag | Purpose |
|------|---------|
| `karaf-release` | Release name — used in resource names and `helm list` |
| `./karaf-chart` | Path to the Helm chart directory |
| `--namespace karaf-ns` | Deploy into this K8s namespace |
| `--set image.repository=...` | Override the ECR image URI at install time |
| `--set image.tag=4.2.16` | Pinned version — never use `latest` in production |
| `--wait` | Block until Deployment is fully rolled out |
| `--timeout 5m` | Fail-fast if something is wrong (no hanging forever) |

---

## Step 6: Verify Everything

```bash
# See all deployed resources
helm status karaf-release -n karaf-ns

# Check pods
kubectl get pods -n karaf-ns -l app.kubernetes.io/name=karaf-chart

# Check the cron job
kubectl get cronjobs -n karaf-ns

# Watch cron jobs fire every minute
kubectl get jobs -n karaf-ns -w

# See cron output (the "print data" output)
kubectl logs -n karaf-ns -l app.kubernetes.io/component=cronjob

# Check HPA (autoscaler)
kubectl get hpa -n karaf-ns

# Check PDB (disruption budget)
kubectl get pdb -n karaf-ns

# Check NetworkPolicy
kubectl get networkpolicy -n karaf-ns
```

---

## Upgrade & Rollback

```bash
# Upgrade (e.g., new image version)
helm upgrade karaf-release ./karaf-chart \
  --namespace karaf-ns \
  --set image.tag=4.2.17 \
  --wait

# View release history
helm history karaf-release -n karaf-ns

# Rollback to previous version
helm rollback karaf-release -n karaf-ns

# Rollback to specific revision
helm rollback karaf-release 1 -n karaf-ns
```

---

## Security Best Practices Implemented

| Practice | Implementation |
|----------|---------------|
| Non-root container | `runAsUser: 1000`, `runAsNonRoot: true` |
| Read-only root filesystem | `readOnlyRootFilesystem: true` + emptyDir volumes |
| No privilege escalation | `allowPrivilegeEscalation: false` |
| Dropped Linux capabilities | `capabilities.drop: [ALL]` |
| Seccomp profile | `seccompProfile: RuntimeDefault` |
| Dedicated ServiceAccount | Separate SA, no token mount |
| Resource limits | CPU/memory requests AND limits |
| Network isolation | NetworkPolicy default-deny |
| Pod anti-affinity | Spread across AZs |
| Zero-downtime upgrades | RollingUpdate + PDB |
| Autoscaling | HPA on CPU + Memory |
| Config externalised | ConfigMap (not baked into image) |
| Image checksum verified | SHA512 verified in Dockerfile |
| No latest tag | Explicit version: 4.2.16 |

---

## File Structure

```
karaf-helm/
├── Dockerfile                          ← Build Rocky9 + JRE11 + Karaf image
└── karaf-chart/
    ├── Chart.yaml                      ← Chart identity (name, version, appVersion)
    ├── values.yaml                     ← All configurable parameters
    ├── .helmignore                     ← Files to exclude from helm package
    └── templates/
        ├── _helpers.tpl                ← Reusable named templates (DRY helpers)
        ├── NOTES.txt                   ← Post-install instructions
        ├── serviceaccount.yaml         ← Dedicated SA with no token mount
        ├── configmap.yaml              ← App config + cron script
        ├── deployment.yaml             ← Main Karaf application
        ├── service.yaml                ← Stable network endpoint
        ├── cronjob.yaml                ← Every-minute cron job
        ├── networkpolicy.yaml          ← Pod-level firewall
        └── poddisruptionbudget.yaml    ← HA during maintenance + HPA
```
