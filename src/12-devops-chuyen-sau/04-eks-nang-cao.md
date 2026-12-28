# EKS nâng cao: Helm, Karpenter, ArgoCD (GitOps)

> **Mục tiêu:**
> - Đóng gói app bằng **Helm** (values theo môi trường), biết khi nào dùng **Kustomize**
> - Tự động thêm/bớt node bằng **Karpenter** (NodePool, EC2NodeClass, Spot, consolidation)
> - Triển khai theo **GitOps** với **Argo CD**: CI build image → cập nhật Git → Argo CD đồng bộ
> - Thiết kế multi-env, bảo mật cluster (Pod Security, NetworkPolicy, policy engine), observability và chi phí
> - Biết khi nào **không nên** dùng EKS
>
> **Liên quan chứng chỉ:** DOP (deployment strategies, GitOps, observability), SAA (cost); CKA/CKAD (Helm, NetworkPolicy, scheduling)
> **Chi phí lab:** Như [EKS cơ bản](03-eks-co-ban.md) (≈ 0.3–0.5 USD/giờ). Karpenter dùng Spot sẽ rẻ hơn node group on-demand. EKS Capability for Argo CD tính phí theo giờ cho mỗi capability (cập nhật: 12/2026).

Chương này tiếp nối [EKS & Kubernetes cơ bản](03-eks-co-ban.md) — cần có cluster đang chạy, đã cài AWS Load Balancer Controller.

## Khái niệm

### Bức tranh tổng thể: từ commit tới Pod

```mermaid
flowchart LR
    DEV[Dev push code] --> CI[GitHub Actions<br/>test · build · scan]
    CI -->|docker push<br/>tag = git sha| ECR[(ECR)]
    CI -->|cập nhật image.tag<br/>commit / PR| GITOPS[(GitOps repo<br/>Helm values)]
    GITOPS -->|Argo CD theo dõi| ARGO[Argo CD<br/>trong cluster]
    ARGO -->|kubectl apply<br/>helm template| K8S[Deployment mới]
    K8S -->|pull| ECR
    KARP[Karpenter] -.Pod Pending → thêm node.-> K8S
```

| Lớp | Công cụ | Trách nhiệm |
|---|---|---|
| Hạ tầng AWS | Terraform | VPC, EKS, IAM, Pod Identity, Karpenter IAM |
| Thành phần nền của cluster | Helm (qua Argo CD) | LB Controller, Karpenter, ESO, metrics, ingress |
| Ứng dụng | Helm chart + Argo CD | Deployment, Service, Ingress, HPA |
| Build artifact | GitHub Actions | Image trên ECR |

**Tại sao GitOps?** CI không cần quyền vào cluster (không phải lưu kubeconfig/credential trong CI), Git là nguồn sự thật duy nhất (audit, rollback = `git revert`), và cluster tự sửa khi ai đó `kubectl edit` tay.

### Helm và Kustomize

| | **Helm** | **Kustomize** |
|---|---|---|
| Cách làm | Template (Go template) + `values.yaml` | YAML thuần + overlay (patch) |
| Phân phối | Chart đóng gói, có version, repository (OCI — ECR chứa được) | Thư mục trong Git |
| Theo môi trường | `values-dev.yaml`, `values-prd.yaml` | `overlays/dev`, `overlays/prd` |
| Hợp với | Phần mềm bên thứ ba, app cần nhiều tham số | App nội bộ đơn giản, ghét template |
| Có sẵn trong kubectl | ❌ | ✅ `kubectl apply -k` |

Hầu hết công ty dùng **cả hai**: cài phần mềm bên thứ ba bằng Helm chart chính thức, app nội bộ dùng Helm chart riêng hoặc Kustomize.

### Karpenter vs Cluster Autoscaler

```mermaid
sequenceDiagram
    participant HPA
    participant Sched as kube-scheduler
    participant K as Karpenter
    participant EC2
    HPA->>Sched: tăng replicas 2 → 8
    Sched-->>Sched: 4 Pod Pending (không đủ chỗ)
    K->>Sched: thấy Pod Pending, đọc requests / nodeSelector / affinity
    K->>EC2: CreateFleet: chọn instance rẻ nhất vừa đủ (vd c7g.xlarge Spot)
    EC2-->>K: node mới (~45–60 giây)
    Sched->>K: xếp Pod lên node mới
    Note over K: Sau khi tải giảm: consolidation<br/>dồn Pod, xoá node thừa / thay node rẻ hơn
```

| | **Cluster Autoscaler** | **Karpenter** |
|---|---|---|
| Cách thêm node | Tăng `desired` của ASG / node group có sẵn | Gọi thẳng EC2 Fleet, **tự chọn instance type** theo Pod |
| Số loại instance | Mỗi node group ~1 loại → nhiều node group | Một NodePool cho phép hàng chục loại |
| Tốc độ | Vài phút | ~1 phút |
| Tối ưu chi phí | Hạn chế | **Consolidation**: dồn Pod, thay node đắt bằng node rẻ |
| Spot | Cần node group Spot riêng | Trộn Spot/On-Demand trong 1 NodePool, tự xử lý interruption |
| Ai duy trì | Cộng đồng Kubernetes | AWS khởi xướng, nay thuộc CNCF/Kubernetes SIG; EKS Auto Mode chạy Karpenter sẵn |

> 📝 **Thi:** "Tự động thêm node khi Pod không xếp được, chọn instance phù hợp, giảm chi phí với Spot" → **Karpenter**. "Scale số Pod theo CPU" → **HPA**. Đừng nhầm hai lớp này.

### GitOps với Argo CD

| Khái niệm | Ý nghĩa |
|---|---|
| **Application** | Một cặp "nguồn trong Git (repo + path + Helm values)" → "đích (cluster + namespace)" |
| **AppProject** | Nhóm Application, giới hạn repo nguồn và namespace đích được phép |
| **Sync** | Áp dụng trạng thái Git vào cluster. `automated` = tự sync khi Git đổi |
| **prune** | Xoá tài nguyên không còn trong Git |
| **selfHeal** | Ai sửa tay bằng kubectl sẽ bị đưa về trạng thái Git |
| **App of apps** | Một Application "root" trỏ tới thư mục chứa các Application khác → bootstrap cả cluster từ một lệnh |
| **ApplicationSet** | Sinh nhiều Application từ một template (mỗi env / mỗi cluster một app) |

Chạy Argo CD theo 2 cách:

| | Tự cài (Helm chart `argo/argo-cd`) | **EKS Capability for Argo CD** (managed) |
|---|---|---|
| Ai vận hành | Bạn (upgrade, HA, backup) | AWS — chạy ngoài worker node của bạn |
| Đăng nhập | Dex / OIDC tự cấu hình | Tích hợp **IAM Identity Center** |
| Đích deploy | Mọi cluster Kubernetes | Chỉ EKS cluster (đăng ký bằng ARN) |
| Tuỳ biến | Đầy đủ (plugin, UI extension) | Một số tính năng không hỗ trợ (CMP, UI extension) |
| Ra mắt | — | GA 11/2025 cùng EKS Capabilities (Argo CD, ACK, kro) (cập nhật: 12/2026) |

## Sơ đồ

Multi-env: tách namespace hay tách cluster?

```mermaid
flowchart TB
    subgraph A["Cách 1: 1 cluster, nhiều namespace"]
      C1[Cluster shared] --> NS1[ns: demo-dev]
      C1 --> NS2[ns: demo-stg]
      C1 --> NS3[ns: demo-prd]
    end
    subgraph B["Cách 2: cluster theo môi trường (khuyến nghị cho prd)"]
      AD[Account dev] --> CD[Cluster dev<br/>ns: demo]
      AP[Account prd] --> CP[Cluster prd<br/>ns: demo]
    end
```

| | Namespace | Cluster riêng (khác account) |
|---|---|---|
| Chi phí | Thấp (1 control plane) | Cao hơn (0.10 USD/giờ mỗi cluster + node) |
| Cô lập | Yếu: chung node, chung control plane, lỗi cấu hình cluster ảnh hưởng mọi env | Mạnh: nâng cấp thử trên dev trước, quyền IAM tách hẳn |
| Hợp với | dev/stg, preview environment theo PR | **prd** luôn tách riêng |

## Thực hành

### 1. Helm chart cho app

Chart đầy đủ: [`examples/eks/helm/demo-web`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/eks/helm/demo-web).

```
demo-web/
├── Chart.yaml            # name, version của chart, appVersion
├── values.yaml           # giá trị mặc định
├── values-dev.yaml       # chỉ ghi phần khác của dev
├── values-prd.yaml       # chỉ ghi phần khác của prd
└── templates/
    ├── _helpers.tpl      # tên, label dùng chung
    ├── configmap.yaml
    ├── deployment.yaml
    ├── service.yaml
    ├── ingress.yaml
    ├── hpa.yaml
    └── pdb.yaml
```

Trích `templates/deployment.yaml`:

```yaml
spec:
  {{- if not .Values.autoscaling.enabled }}
  replicas: {{ .Values.replicaCount }}      # có HPA thì để HPA quản lý replicas
  {{- end }}
  template:
    metadata:
      annotations:
        # ConfigMap đổi → checksum đổi → Pod được tạo lại để nhận giá trị mới
        checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
    spec:
      containers:
        - name: web
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
          envFrom:
            - configMapRef:
                name: {{ include "demo-web.fullname" . }}
            {{- if .Values.existingSecret }}
            - secretRef:
                name: {{ .Values.existingSecret }}
            {{- end }}
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
```

`values-prd.yaml` chỉ ghi phần khác:

```yaml
env:
  APP_ENV: production
existingSecret: demo-web-secret      # do External Secrets Operator tạo
resources:
  requests: { cpu: 250m, memory: 256Mi }
  limits: { memory: 512Mi }
autoscaling: { enabled: true, minReplicas: 3, maxReplicas: 20 }
ingress:
  host: app.example.com
  certificateArn: arn:aws:acm:ap-northeast-1:<ACCOUNT_ID>:certificate/<id>
```

Các lệnh hay dùng:

```bash
cd examples/eks/helm
helm lint demo-web -f demo-web/values-prd.yaml
helm template demo-web-prd demo-web -f demo-web/values-prd.yaml | less   # xem YAML sinh ra

# Cài hoặc nâng cấp (idempotent) — lệnh dùng trong CI nếu không dùng GitOps
helm upgrade --install demo-web demo-web -n demo --create-namespace \
  -f demo-web/values-dev.yaml \
  --set image.repository=<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web \
  --set image.tag=$(git rev-parse --short HEAD) \
  --atomic --timeout 5m          # lỗi → tự rollback

helm list -n demo
helm history demo-web -n demo
helm rollback demo-web 3 -n demo
```

**Lưu chart trên ECR (OCI):**

```bash
aws ecr create-repository --repository-name charts/demo-web
aws ecr get-login-password | helm registry login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com
helm package demo-web                       # → demo-web-0.1.0.tgz
helm push demo-web-0.1.0.tgz oci://<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/charts
```

**Kustomize** — cùng mục đích, không template:

```
k8s/
├── base/            # deployment.yaml, service.yaml, kustomization.yaml
└── overlays/
    ├── dev/kustomization.yaml
    └── prd/kustomization.yaml
```

```yaml
# overlays/prd/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: demo
resources:
  - ../../base
images:
  - name: demo-web
    newName: <ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web
    newTag: abc1234
patches:
  - target: { kind: Deployment, name: demo-web }
    patch: |-
      - op: replace
        path: /spec/replicas
        value: 3
```

```bash
kubectl kustomize overlays/prd     # xem kết quả
kubectl apply -k overlays/prd
```

### 2. Karpenter

**Chuẩn bị bằng Terraform** (submodule Karpenter của `terraform-aws-modules/eks` tạo IAM role cho controller qua Pod Identity, node role, SQS queue nhận thông báo Spot interruption):

```hcl
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 21.0"

  cluster_name = module.eks.cluster_name

  # Node do Karpenter tạo dùng role này (có sẵn quyền pull ECR, SSM)
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}
```

Code mẫu [`examples/eks/terraform`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/eks/terraform) đã gắn tag `karpenter.sh/discovery = demo-eks` cho private subnet và security group của node — Karpenter dựa vào tag này để biết đặt node ở đâu.

**Cài controller** (chạy trên managed node group có sẵn, không chạy trên node do chính nó tạo):

```bash
helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --version <phiên bản mới nhất, vd 1.x> \
  -n kube-system \
  --set settings.clusterName=demo-eks \
  --set settings.interruptionQueue=<tên SQS queue từ output module karpenter> \
  --set controller.resources.requests.cpu=500m \
  --set controller.resources.requests.memory=512Mi
```

**EC2NodeClass** — node trông như thế nào (AMI, subnet, SG, role):

```yaml
apiVersion: karpenter.k8s.aws/v1
kind: EC2NodeClass
metadata:
  name: default
spec:
  role: <tên node IAM role từ output module karpenter>
  amiSelectorTerms:
    - alias: al2023@latest        # production: ghim phiên bản cụ thể, vd al2023@v20261201
  subnetSelectorTerms:
    - tags:
        karpenter.sh/discovery: demo-eks
  securityGroupSelectorTerms:
    - tags:
        karpenter.sh/discovery: demo-eks
  metadataOptions:
    httpTokens: required          # IMDSv2
    httpPutResponseHopLimit: 1    # Pod không lấy được credential của node qua IMDS
```

**NodePool** — được phép tạo node loại gì, tối đa bao nhiêu, khi nào thu hồi:

```yaml
apiVersion: karpenter.sh/v1
kind: NodePool
metadata:
  name: general
spec:
  template:
    spec:
      nodeClassRef:
        group: karpenter.k8s.aws
        kind: EC2NodeClass
        name: default
      requirements:
        - key: karpenter.sh/capacity-type
          operator: In
          values: ["spot", "on-demand"]       # ưu tiên Spot, hết Spot thì On-Demand
        - key: kubernetes.io/arch
          operator: In
          values: ["amd64", "arm64"]          # arm64 = Graviton, rẻ hơn ~20% (image phải multi-arch)
        - key: karpenter.k8s.aws/instance-category
          operator: In
          values: ["c", "m", "r"]
        - key: karpenter.k8s.aws/instance-generation
          operator: Gt
          values: ["5"]
      expireAfter: 720h                       # thay node sau 30 ngày → luôn có AMI mới
  limits:
    cpu: "100"                                # trần tổng CPU, chặn hoá đơn bất ngờ
  disruption:
    consolidationPolicy: WhenEmptyOrUnderutilized
    consolidateAfter: 1m
    budgets:
      - nodes: "10%"                          # mỗi lần chỉ thu hồi tối đa 10% node
```

```bash
kubectl apply -f ec2nodeclass.yaml -f nodepool.yaml
kubectl -n demo scale deploy demo-web --replicas=30
kubectl get nodeclaims -w                     # Karpenter tạo node mới
kubectl get nodes -L karpenter.sh/capacity-type,node.kubernetes.io/instance-type
kubectl -n kube-system logs deploy/karpenter -f
kubectl -n demo scale deploy demo-web --replicas=2   # vài phút sau node thừa bị consolidation xoá
```

> ⚠️ **Cảnh báo:** Workload chạy trên Spot phải chịu được việc bị dừng với **2 phút báo trước**: chạy ≥ 2 replica, có **PodDisruptionBudget**, xử lý `SIGTERM` (graceful shutdown). Job dài, DB, stateful → dùng NodePool riêng `on-demand`.

### 3. GitOps với Argo CD

**Cài Argo CD** (tự cài; hoặc bật EKS Capability for Argo CD trong Console **EKS → Cluster → Capabilities**):

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace \
  --set configs.params."server\.insecure"=true

kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8080:80     # mở http://localhost:8080, user admin
```

**Cấu trúc GitOps repo** (tách khỏi repo code ứng dụng):

```
gitops-repo/
├── apps/                       # app of apps: mỗi file là 1 Application
│   ├── demo-web-dev.yaml
│   └── demo-web-prd.yaml
├── charts/
│   └── demo-web/               # Helm chart (hoặc tham chiếu chart OCI trên ECR)
│       ├── values-dev.yaml     # CI sửa image.tag ở đây
│       └── values-prd.yaml
└── platform/                   # LB controller, Karpenter, ESO... cũng quản lý bằng Argo CD
```

**Application** ([`examples/eks/argocd/application.yaml`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/eks/argocd)):

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: demo-web-prd
  namespace: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io   # xoá Application → xoá tài nguyên (cả ALB)
spec:
  project: demo
  source:
    repoURL: https://github.com/<OWNER>/<GITOPS_REPO>.git
    targetRevision: main
    path: charts/demo-web
    helm:
      valueFiles: [values-prd.yaml]
  destination:
    server: https://kubernetes.default.svc
    namespace: demo
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true]
```

```bash
kubectl apply -f examples/eks/argocd/project.yaml -f examples/eks/argocd/app-of-apps.yaml
# CLI
argocd app list
argocd app get demo-web-prd
argocd app history demo-web-prd
argocd app rollback demo-web-prd <id>     # tạm thời; cách chuẩn là git revert
```

**CI cập nhật GitOps repo** — job trong workflow của repo ứng dụng, chạy sau khi push image (phần build/push và OIDC giống [Pipeline ECS](../08-cicd/02-pipeline-ecs.md)):

```yaml
  bump-gitops:
    needs: build-and-push
    runs-on: ubuntu-latest
    environment: prd                 # bắt buộc duyệt tay trước khi lên prd
    steps:
      - uses: actions/checkout@v4
        with:
          repository: <OWNER>/<GITOPS_REPO>
          token: ${{ secrets.GITOPS_TOKEN }}       # fine-grained PAT hoặc GitHub App, chỉ quyền contents:write repo này
      - name: Update image tag
        run: |
          yq -i '.image.tag = "${{ github.sha }}"' charts/demo-web/values-prd.yaml
          git config user.name  "ci-bot"
          git config user.email "ci-bot@users.noreply.github.com"
          git commit -am "deploy(demo-web): prd → ${{ github.sha }}"
          git push
```

```mermaid
sequenceDiagram
    participant Dev
    participant App as App repo + Actions
    participant ECR
    participant Git as GitOps repo
    participant Argo as Argo CD
    participant K8s as EKS
    Dev->>App: merge PR vào main
    App->>App: test, build, Trivy scan
    App->>ECR: push demo-web:<sha>
    App->>Git: commit image.tag = <sha> (values-dev.yaml)
    Argo->>Git: poll / webhook phát hiện thay đổi
    Argo->>K8s: sync → rolling update
    K8s->>ECR: pull <sha>
    Argo-->>Dev: trạng thái Synced / Healthy (Slack notification)
    Note over App,Git: prd: PR sửa values-prd.yaml → review → merge
```

Thay vì CI tự commit, có thể dùng **Argo CD Image Updater**: theo dõi ECR, tự ghi tag mới vào Git. Đơn giản hơn cho dev; với prd nên đi qua PR để có người duyệt.

**Chiến lược deploy nâng cao**: **Argo Rollouts** thay Deployment bằng `Rollout` hỗ trợ canary / blue-green, chuyển traffic dần qua ALB weighted target group, tự rollback theo metric (Prometheus / CloudWatch) — tương đương blue/green của ECS ở chương [Blue/Green](../08-cicd/04-blue-green.md).

### 4. Bảo mật cluster

| Lớp | Công cụ | Làm gì |
|---|---|---|
| Truy cập API | Access entries, endpoint private, `endpoint_public_access_cidrs` | Ai được gọi cluster, từ đâu |
| RBAC | Role / RoleBinding theo namespace | Dev chỉ sửa được namespace của team |
| Pod Security | **Pod Security Standards** (label namespace `pod-security.kubernetes.io/enforce: restricted`) | Chặn Pod privileged, chạy root, hostPath |
| Mạng | **NetworkPolicy** (VPC CNI hỗ trợ sẵn, bật `enableNetworkPolicy`) | Mặc định chặn hết, chỉ mở luồng cần thiết |
| Policy engine | **Kyverno** hoặc **OPA Gatekeeper** | Bắt buộc có `resources`, chỉ cho image từ ECR của công ty, bắt buộc label owner |
| Image | ECR scan (Inspector), Trivy trong CI, ký image (Notation/cosign + AWS Signer) | Không deploy image có lỗ hổng nghiêm trọng / chưa ký |
| Secret | External Secrets Operator + Secrets Manager; KMS envelope encryption cho etcd | Không lưu secret trong Git |
| Runtime | **GuardDuty EKS Protection / Runtime Monitoring** | Phát hiện hành vi bất thường trong Pod |
| Node | AMI tối giản (Bottlerocket), IMDSv2 hop limit 1 | Pod không đánh cắp credential của node |

NetworkPolicy mẫu — chỉ cho Ingress (ALB) và Pod cùng namespace gọi vào `demo-web`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: demo-web-allow, namespace: demo }
spec:
  podSelector:
    matchLabels: { app.kubernetes.io/name: demo-web }
  policyTypes: [Ingress]
  ingress:
    - from:
        - podSelector: {}                     # Pod cùng namespace
        - ipBlock: { cidr: 10.20.0.0/16 }     # ALB trong VPC (target-type ip)
      ports:
        - port: 3000
```

Kyverno policy mẫu — chỉ cho phép image từ ECR của công ty:

```yaml
apiVersion: kyverno.io/v1
kind: ClusterPolicy
metadata: { name: restrict-image-registries }
spec:
  validationFailureAction: Enforce
  rules:
    - name: only-company-ecr
      match: { any: [{ resources: { kinds: [Pod] } }] }
      validate:
        message: "Image phải lấy từ ECR của công ty."
        pattern:
          spec:
            containers:
              - image: "<ACCOUNT_ID>.dkr.ecr.*.amazonaws.com/*"
```

### 5. Observability

| Nhu cầu | Lựa chọn trên AWS |
|---|---|
| Metric cluster/Pod | **Container Insights** (add-on `amazon-cloudwatch-observability`) |
| Prometheus metric của app | **Amazon Managed Service for Prometheus (AMP)** — scraper managed hoặc ADOT collector `remote_write` |
| Dashboard | **Amazon Managed Grafana (AMG)** đọc AMP + CloudWatch, đăng nhập bằng Identity Center |
| Log | Fluent Bit → CloudWatch Logs (hoặc OpenSearch, S3) |
| Trace | **ADOT** (AWS Distro for OpenTelemetry) → X-Ray / CloudWatch Application Signals |
| Cảnh báo | AMP alert manager / CloudWatch alarm → SNS → Slack |

```mermaid
flowchart LR
    APP[Pod: /metrics<br/>OTel SDK] --> ADOT[ADOT collector<br/>hoặc AMP managed scraper]
    ADOT -->|remote_write| AMP[(Amazon Managed<br/>Prometheus)]
    ADOT -->|traces| XRAY[X-Ray]
    FB[Fluent Bit DaemonSet] --> CWL[(CloudWatch Logs)]
    AMP --> AMG[Managed Grafana]
    CWL --> AMG
    AMP -->|alert rules| SNS[SNS → Slack]
```

Bộ metric tối thiểu: tỉ lệ lỗi 5xx và p95 latency của Ingress, CPU/memory so với `requests`, số Pod restart, Pod Pending, node NotReady, số lần Karpenter bị Spot interruption.

### 6. Chi phí

| Hạng mục | Mẹo giảm |
|---|---|
| Control plane 0.10 USD/giờ/cluster | Gộp dev/stg vào ít cluster; **luôn nâng cấp kịp** để tránh extended support 0.60 USD/giờ |
| Node | Karpenter + Spot + Graviton; đặt `requests` sát thực tế (dùng VPA ở chế độ recommend hoặc Kubecost để xem) |
| NAT Gateway | VPC endpoint cho ECR, S3, STS, CloudWatch Logs |
| Load balancer | `group.name` để nhiều Ingress dùng chung 1 ALB |
| Chia chi phí theo team | **Split Cost Allocation Data for EKS** trong CUR (chia theo namespace / label), **Kubecost** / OpenCost |

## Kiểm tra kết quả

```bash
# Helm
helm list -A
helm get values demo-web -n demo

# Karpenter
kubectl get nodepools,ec2nodeclasses,nodeclaims
kubectl get nodes -L karpenter.sh/nodepool,karpenter.sh/capacity-type

# Argo CD
argocd app list            # STATUS Synced, HEALTH Healthy
kubectl -n demo get deploy demo-web -o jsonpath='{.spec.template.spec.containers[0].image}'; echo

# Thử selfHeal: sửa tay rồi xem Argo CD đưa về
kubectl -n demo scale deploy demo-web --replicas=7
sleep 30 && kubectl -n demo get deploy demo-web     # quay về số replicas trong Git (nếu HPA tắt)
```

## Dọn dẹp tài nguyên

```bash
# 1. Xoá Application (finalizer sẽ xoá Ingress → LB Controller xoá ALB)
kubectl -n argocd delete application root demo-web-prd demo-web-dev --ignore-not-found
kubectl delete ingress --all -A

# 2. Thu hồi node của Karpenter TRƯỚC khi gỡ Karpenter (nếu không, EC2 bị bỏ lại)
kubectl delete nodepool --all
kubectl get nodeclaims -w                    # chờ trống
helm uninstall karpenter -n kube-system

# 3. Gỡ Argo CD và các chart còn lại
helm uninstall argocd -n argocd

# 4. Xoá cluster theo chương EKS cơ bản (terraform destroy)
# 5. Kiểm tra EC2 instance có tag karpenter.sh/nodepool còn sót
aws ec2 describe-instances --filters "Name=tag-key,Values=karpenter.sh/nodepool" \
  "Name=instance-state-name,Values=running" --query 'Reservations[].Instances[].InstanceId'
```

## Khi nào **không** nên dùng EKS

- Team nhỏ, vài web service/API, không ai có kinh nghiệm Kubernetes → **ECS Fargate** đủ và rẻ hơn về công vận hành.
- Workload theo sự kiện, chạy ngắt quãng → **Lambda**.
- Chưa có người chịu trách nhiệm nâng cấp cluster 2–3 lần/năm, theo dõi add-on, CVE.
- Chỉ vì "Kubernetes đang hot" — chi phí thật nằm ở **thời gian của người vận hành**, không phải 73 USD/tháng của control plane.

## Ghi nhớ cho kỳ thi

- **GitOps** (Argo CD / Flux): Git là nguồn sự thật, cluster tự kéo thay đổi, CI không cần credential vào cluster.
- **Helm** = package manager cho Kubernetes; chart lưu được trên **ECR (OCI)**.
- **Karpenter** = node autoscaling linh hoạt, Spot, consolidation; **HPA** = số Pod; **VPA** = CPU/RAM mỗi Pod.
- Spot interruption 2 phút → workload phải stateless, nhiều replica, có PDB.
- Prometheus/Grafana managed → **AMP / AMG**; tracing → **ADOT + X-Ray**.
- Phát hiện mối đe doạ trong cluster → **GuardDuty EKS Protection / Runtime Monitoring**.
- Canary/blue-green trên Kubernetes → **Argo Rollouts** (hoặc Flagger); trên ECS → ECS blue/green / CodeDeploy.
- **CKA/CKAD:** Helm, NetworkPolicy, RBAC, scheduling (affinity, taints/tolerations), probe, resource requests đều là chủ đề thi.

## Câu hỏi ôn tập

**1.** Một công ty muốn CI pipeline không giữ bất kỳ credential nào để truy cập cluster EKS production, đồng thời mọi thay đổi trên cluster phải có lịch sử review. Giải pháp nào?

<details><summary>Đáp án</summary>

**GitOps với Argo CD (hoặc Flux)** chạy trong cluster: CI chỉ build/push image và tạo PR cập nhật tag trong GitOps repo. Argo CD kéo thay đổi từ Git và áp dụng. Lịch sử thay đổi = lịch sử Git (PR, review), rollback = `git revert`.
</details>

**2.** Cluster có nhiều loại workload (web nhẹ, batch cần nhiều RAM, job ML cần GPU). Team phải duy trì 6 managed node group và Cluster Autoscaler, chi phí cao vì node thường dư. Cách cải thiện?

<details><summary>Đáp án</summary>

Dùng **Karpenter** (hoặc **EKS Auto Mode**): một vài NodePool với requirement rộng, Karpenter chọn instance vừa với Pod đang Pending, trộn Spot/On-Demand, và **consolidation** gom Pod để xoá node thừa.
</details>

**3.** Sau khi chuyển một service sang node Spot do Karpenter quản lý, thỉnh thoảng người dùng gặp lỗi 502 trong vài giây. Nên kiểm tra những gì?

<details><summary>Đáp án</summary>

Service phải có **≥ 2 replica rải trên nhiều node/AZ**, có **PodDisruptionBudget**, app xử lý **SIGTERM** (graceful shutdown, ngừng nhận request, hoàn thành request đang xử lý), `readinessProbe` đúng, và `terminationGracePeriodSeconds` + deregistration delay của ALB phù hợp. Karpenter cần interruption queue (SQS) để drain node trước khi Spot bị thu hồi.
</details>

**4.** Team muốn dashboard Grafana cho metric Prometheus của 5 cluster EKS mà không phải tự vận hành Prometheus server và Grafana. Dùng dịch vụ nào?

<details><summary>Đáp án</summary>

**Amazon Managed Service for Prometheus** (thu thập bằng managed scraper hoặc ADOT collector `remote_write`) + **Amazon Managed Grafana** làm dashboard, đăng nhập qua IAM Identity Center.
</details>

**5.** Một kỹ sư sửa trực tiếp số replicas bằng `kubectl scale` trên production, nhưng vài phút sau số replicas quay về như cũ. Vì sao?

<details><summary>Đáp án</summary>

Application của Argo CD bật `syncPolicy.automated.selfHeal: true`: Argo CD phát hiện cluster lệch so với Git và đưa về trạng thái trong Git. Muốn đổi thì sửa giá trị trong GitOps repo (qua PR).
</details>
