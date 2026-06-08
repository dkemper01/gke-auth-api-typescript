# GKE Auth Sandbox Hello World API Secured via IAP

A demo project that shows how to run an Express and TypeScript service on GKE (or locally) with a focus on minimal, secure image creation and container practices. This includes running a strict ESM Node.js application as a non-root user. Complete with Express middleware. Mildly opinionated, moderately helpful, and slightly amusing.

## What's in this repo
- `src/`: The TypeScript Express application, structured Pino logging, and the custom `jose` JWT validation middleware.
- `package.json`: Hardened dependency management with strict scripts for compilation and execution.
- `Dockerfile`: Hardened multi-stage build running as a non-root user (`node` UID 1000).
- `infra/`: Multi-layered Terraform manifests (`layer1-platform`, `layer2-workloads`) to provision your infrastructure.

## Quick Overview

The application exposes two endpoints:
- `GET /`: A health-check / hello world endpoint. Great for load balancer health checks, but bypassed at the application layer while remaining protected at the edge by IAP.
- `GET /secure`: Endpoint protected by Identity-Aware Proxy (IAP) JWT validation logic. The code fetches Google's public JWKs and validates the token using the `jose` package.

The `Dockerfile` has been hardened:
- Uses a multi-stage compilation strategy to keep build-time dependencies entirely out of the production image.
- Operates strictly under the native non-root `node` user context (UID 1000) to maintain security boundary containment.

---

## 🛠️ Step 1: Infrastructure Bootstrapping & IAM Configuration

Because this sandbox utilizes modern GCP architecture (where the insecure auto-generation of sweeping Editor roles for default service accounts is disabled), the cloud platform plane and terminal identity must be explicitly bootstrapped before running builds or deployments.

### 1. Global Project Variables
Set these variables in your active terminal session to map your sandbox metadata environment:
```bash
export PROJECT_ID="gke-auth-sbx-internal-express"
export PROJECT_NUMBER="123456789091"
export USER_EMAIL="me01@gmail.com"
```

### 2. Elevate Deployer Privileges (Project Owner)
Grant your own identity the explicit core privileges required to submit remote container builds and control the underlying cloud storage deployment staging buckets:
```bash
# Grant Cloud Build Editor to execute remote build pipelines
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="user:$USER_EMAIL" \
    --role="roles/cloudbuild.builds.editor"

# Grant Storage Admin to manage source code archive buckets
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="user:$USER_EMAIL" \
    --role="roles/storage.admin"
```

### 3. Provision the Target Artifact Registry
Create the native target Docker repository inside your sandbox project boundaries:
```bash
gcloud artifacts repositories create gke-auth-sandbox-express-repo \
    --repository-format=docker \
    --location=us-central1 \
    --project=$PROJECT_ID
```

### 4. Hardening the Cloud Build Runner
Authorize the default Compute Engine service account (which Cloud Build operates under by default) to read source archives, stream build logs, and push compiled container images:
```bash
# Allow reading the source code tarball from the GCS staging bucket
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="serviceAccount:$PROJECT_NUMBER-compute@developer.gserviceaccount.com" \
    --role="roles/storage.objectViewer"

# Allow streaming compilation outputs to Cloud Logging
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="serviceAccount:$PROJECT_NUMBER-compute@developer.gserviceaccount.com" \
    --role="roles/logging.logWriter"

# Allow pushing compiled container layers into Artifact Registry
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="serviceAccount:$PROJECT_NUMBER-compute@developer.gserviceaccount.com" \
    --role="roles/artifactregistry.writer"
```

### 5. Establish Cross-Project Node Registry Trust
To allow the GKE Autopilot computing cluster nodes to natively pull private images from your project repository without wrestling with short-lived Kubernetes secret tokens, explicitly grant the GKE Node service identity read clearance:
```bash
gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="serviceAccount:$PROJECT_NUMBER-compute@developer.gserviceaccount.com" \
    --role="roles/artifactregistry.reader"
```

---

## 🚀 Step 2: Remote Container Builds via Google Cloud Build

To completely bypass local Docker daemon dependencies and local cross-compilation mismatches, build and push your Express container directly within the Google Cloud infrastructure backbone using **Cloud Build**:

```bash
gcloud builds submit \
    --tag us-central1-docker.pkg.dev/$PROJECT_ID/gke-auth-sandbox-express-repo/expressapi-auth-sandbox-app:v1 \
    --project $PROJECT_ID .
```

---

## 🔐 Step 3: GKE Workload Deployment & IAP Integration

### The Dynamic Audience Trap
When Identity-Aware Proxy mints its cryptographic JWT assertion header (`x-goog-iap-jwt-assertion`), it declares the target audience claim (`aud`) using the strictly formatted **Numeric Project Number** and the dynamically provisioned **Backend Service ID**:
`/projects/<PROJECT_NUMBER>/global/backendServices/<BACKEND_SERVICE_ID>`

Because the GKE Gateway controller generates this Backend Service asynchronously *after* resources are declared, the app dynamically handles this via environment variables injected by a Kubernetes ConfigMap.

### 1. Update the Workloads Configuration
Ensure your `infra/layer2-workloads/terraform.tfvars` file contains your accurate dynamically discovered backend identifier:
```hcl
iap_backend_numeric_id = "1234567841223654321"
```

### 2. The Configuration Bridge (`main.tf`)
The workload manifests use the native fields to resolve the project number dynamically and feed keys to the runtime via an explicit `envFrom` block:

```hcl
data "google_project" "current" {
  project_id = var.project_id
}

resource "kubernetes_config_map" "expressapi_config" {
  metadata {
    name      = "auth-sbx-expressapi-auth-config"
    namespace = "default"
  }
  data = {
    IAP_EXPECTED_AUDIENCE = var.iap_backend_numeric_id == "PENDING" ? "PENDING_BOOTSTRAP" : "/projects/${data.google_project.current.number}/global/backendServices/${var.iap_backend_numeric_id}"
  }
}
```

### 3. Deploy and Rollout Workloads
```bash
# Provision infrastructure changes
cd infra/layer2-workloads
terraform apply

# Trigger a rolling update to force the pod to ingest the fresh environment variables
kubectl rollout restart deployment auth-sbx-expressapi-deployment

# Monitor Autopilot scaling up nodes and scheduling the pods
kubectl get pods -w
```

---

## 🔑 Step 4: Machine-to-Machine (M2M) Authentication Ceremony

To bypass the edge IAP perimeter proxy, you must generate an OpenID Connect (OIDC) identity token acting as your authorized machine-to-machine (M2M) service account, explicitly targeted at your project's frontend IAP OAuth Client ID.

### 1. Extracting the Gateway TLS Certificate Locally
Since the environment enforces explicit certificate verification, pull the public certificate down from your Kubernetes TLS secret directly to bypass browser validation security errors cleanly:

```bash
kubectl get secret gke-auth-sandbox-certificate \
    -n default \
    -o jsonpath='{.data.tls\.crt}' | base64 --decode > gateway.crt
```

### 2. Configure Token Generation Clearance
Before requesting tokens on behalf of the service account, grant your user identity the token creation permission:

```bash
export M2M_SA="gke-auth-sandbox-express-m2m@$PROJECT_ID.iam.gserviceaccount.com"

gcloud iam service-accounts add-iam-policy-binding $M2M_SA \
    --member="user:$USER_EMAIL" \
    --role="roles/iam.serviceAccountTokenCreator" \
    --project=$PROJECT_ID
```

### 3. Fetch the Token and Execute the Handshake
Target your specific configuration coordinates, retrieve the profile-enforced token, and call the public gateway endpoint:

```bash
# Establish environment variables
export GATEWAY_IP="136.110.xxx.xxx"
export IAP_CLIENT_ID="123456789012-k11sgcbvfm99pnuegqljg8pg485o3jn2.apps.googleusercontent.com"

# Clear any shell type declarations and fetch identity token
unset OIDC_TOKEN
export OIDC_TOKEN=$(gcloud auth print-identity-token \
    --impersonate-service-account=$M2M_SA \
    --audiences=$IAP_CLIENT_ID \
    --include-email \
    --project=$PROJECT_ID)

# Execute the authenticated handshake against the secure route
curl --cacert gateway.crt -i -H "Authorization: Bearer $OIDC_TOKEN" https://api.$GATEWAY_IP.nip.io/secure
```

An authorized, successful request bypasses the edge proxy, hits your pod, completes the cryptographic backend validation via `jose`, and returns a clean `200 OK`:
```json
{
  "status": "Authenticated and Cryptographically Verified via IAP",
  "detected_aud_claim": "/projects/160318912891/global/backendServices/1234567890123656805",
  "email": "gke-auth-sandbox-express-m2m@gke-auth-sbx-internal-express.iam.gserviceaccount.com",
  "user_id": "accounts.google.com:117511662788955818373"
}
```

---

## 🛠️ Useful Development Commands

### Run Locally (Without Docker)
If you want to run the application locally for quick verification:

```bash
npm install
npm run dev
```

Then visit http://localhost:8080/ to see the local server check.

### Verifying Local Container Privilege Containment
To validate the container runs as the strictly non-root user (UID 1000):

```bash
docker build -t gke-expressapi-auth-sandbox:local .
docker run --rm --entrypoint id gke-expressapi-auth-sandbox:local
# Expected output contains: uid=1000(node) gid=1000(node)
```

### Inspecting In-Cluster Environment Integrity
Because `zsh` prompts hide missing trailing newlines inside raw ConfigMap strings by adding a tailing `%` character, pass a formatting break explicitly to audit raw ground-truth values:
```bash
kubectl get configmap auth-sbx-expressapi-auth-config -o jsonpath='{.data.IAP_EXPECTED_AUDIENCE}{"\n"}'
```

### Manual GKE Gateway API Reconciliation
If the L7 Cloud Load Balancer controller enters an exponential backoff state before syncing routes, force immediate resource evaluation:
```bash
kubectl annotate gateway auth-sbx-external-http-gateway networking.gke.io/reconcile-hack=$(date +%s) --overwrite -n default
```

## License
Pick whatever license you like. This repo is a sandbox environment, so it's unlikely to cause international incidents. Enjoy!