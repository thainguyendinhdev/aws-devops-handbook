# EKS & Kubernetes cơ bản

> **Mục tiêu:**
> - Hiểu Kubernetes qua lăng kính ECS (bạn đã học ở Phần VI): cái gì tương ứng với cái gì
> - Nắm kiến trúc EKS: control plane, các lựa chọn data plane (managed node group, Fargate, Auto Mode), VPC CNI, IAM (access entries, Pod Identity)
> - Tự dựng cluster bằng **eksctl** và **Terraform**, deploy app mẫu với Deployment + Service + Ingress (ALB) + HPA
> - Đưa secret từ Secrets Manager vào Pod, xem log, debug các lỗi phổ biến, nâng cấp cluster
>
> **Liên quan chứng chỉ:** DOP, SAA (chọn ECS hay EKS), SOA; nền tảng cho **CKA / CKAD** (chứng chỉ của CNCF)
> **Chi phí lab:** ⚠️ EKS **control plane 0.10 USD/giờ** (~73 USD/tháng) kể cả khi không chạy Pod nào + 2 node t3.medium (~0.11 USD/giờ) + NAT Gateway (~0.062 USD/giờ) + ALB (~0.0243 USD/giờ). Tổng **≈ 0.3–0.5 USD/giờ** ở Tokyo (cập nhật: 12/2026). Dọn ngay sau lab.

## Khái niệm

### Kubernetes cho người đã biết ECS

Nếu bạn đã làm [lab ECS Fargate](../06-ecs/04-lab-ecs-fargate.md), phần lớn khái niệm đã quen — chỉ khác tên và mức độ "tự làm".

| ECS | Kubernetes / EKS | Ghi chú |
|---|---|---|
| Cluster | Cluster | EKS tính phí control plane theo giờ, ECS thì không |
| Task definition | **Pod spec** (nằm trong `Deployment.spec.template`) | Khai báo image, CPU/memory, env, probe |
| Task | **Pod** | 1 hoặc nhiều container chia sẻ network |
| Service (giữ N task, rolling update) | **Deployment** (+ ReplicaSet) | `replicas`, `strategy.rollingUpdate` |
| Service + target group (để ALB tìm task) | **Service** (ClusterIP) + **Ingress** | Service = IP ảo ổn định trong cluster; Ingress = rule HTTP từ ngoài vào |
| ALB do bạn tạo, gắn target group vào ECS service | **AWS Load Balancer Controller** đọc Ingress rồi **tự tạo ALB** | Xoá Ingress → ALB bị xoá |
| Service Auto Scaling | **HPA** (Horizontal Pod Autoscaler) | Cần metrics-server |
| Capacity provider / ASG | **Node group**, **Karpenter**, Fargate profile, **Auto Mode** | Ai tạo EC2 để chạy Pod |
| Env trong task def, `secrets` | **ConfigMap**, **Secret** (+ External Secrets Operator) | Secret của K8s chỉ là base64, không phải mã hoá |
| Task role | **Pod Identity** (hoặc IRSA) gắn với **ServiceAccount** | Quyền IAM cho code trong Pod |
| Task execution role | Node IAM role (pull ECR) | |
| awsvpc network mode | **VPC CNI**: mỗi Pod một IP thật của VPC | |
| Service Connect / Cloud Map | **CoreDNS**: `demo-web.demo.svc.cluster.local` | Service discovery có sẵn |
| ECS Exec | `kubectl exec` | |
| CloudWatch Logs (awslogs) | **Fluent Bit** / Container Insights | Phải tự cài agent |
| — | **Namespace** | Ngăn chia logic trong 1 cluster (dev, team-a...) |
| — | **DaemonSet**, **StatefulSet**, **Job / CronJob** | Mỗi node 1 Pod / Pod có danh tính cố định / chạy một lần, định kỳ |

> 💡 **Mẹo:** So sánh khi nào chọn ECS, khi nào chọn EKS ở chương [ECS vs EKS vs App Runner vs Lambda](../06-ecs/07-so-sanh.md). Tóm lại: EKS đáng tiền khi bạn **cần hệ sinh thái Kubernetes** (Helm chart, operator, GitOps, multi-cloud) hoặc team đã biết K8s; còn chỉ chạy vài web service thì ECS đơn giản và rẻ hơn.

### Các đối tượng Kubernetes cần biết

```mermaid
flowchart LR
    U((User)) --> ALB[ALB<br/>do LB Controller tạo]
    subgraph Cluster
      ING[Ingress<br/>rule HTTP] -.cấu hình.-> ALB
      ALB --> SVC[Service<br/>ClusterIP]
      SVC --> P1[Pod]
      SVC --> P2[Pod]
      DEP[Deployment] -->|quản lý| RS[ReplicaSet]
      RS --> P1
      RS --> P2
      HPA[HPA] -->|chỉnh replicas| DEP
      CM[ConfigMap] -.env.-> P1
      SEC[Secret] -.env.-> P1
      SA[ServiceAccount<br/>+ Pod Identity] -.quyền IAM.-> P1
    end
```

> 📝 **Thi:** Với `target-type: ip`, ALB gửi **thẳng tới IP của Pod** (nhờ VPC CNI), không qua NodePort. Đây là lựa chọn mặc định nên dùng, và là bắt buộc với Pod chạy trên Fargate.

### Kiến trúc EKS

```mermaid
flowchart TB
    subgraph AWS["AWS quản lý (account của AWS)"]
      API[Kubernetes API server<br/>multi-AZ]
      ETCD[(etcd)]
      CTRL[scheduler<br/>controller-manager]
      API --- ETCD
      API --- CTRL
    end
    subgraph VPC["VPC của bạn"]
      subgraph Private["Private subnets (3 AZ)"]
        N1[Node EC2<br/>kubelet + VPC CNI]
        N2[Node EC2]
        FG[Fargate Pod]
      end
      ENI[ENI của control plane<br/>trong subnet của bạn]
    end
    DEV[kubectl / CI] -->|HTTPS 443<br/>public hoặc private endpoint| API
    API --> ENI --> N1
    API --> ENI --> N2
    N1 -->|đăng ký node| API
```

- **Control plane** (API server, etcd, scheduler) do AWS chạy, multi-AZ, tự vá. Bạn trả 0.10 USD/giờ/cluster.
- **Data plane** (nơi Pod chạy) — bạn chọn:

| Data plane | Ai quản lý EC2 | Hợp khi | Lưu ý |
|---|---|---|---|
| **Managed node group** | Bạn chọn instance type; EKS tạo ASG, cập nhật AMI theo lệnh | Mặc định, dễ hiểu, dùng trong lab này | Bạn vẫn phải lên lịch upgrade AMI |
| **Self-managed nodes** | Bạn tự lo hết (ASG, AMI, join cluster) | AMI tuỳ biến đặc biệt | Ít dùng |
| **Fargate** | AWS, mỗi Pod một micro-VM | Workload nhỏ, không muốn quản lý node | Không DaemonSet, không GPU, chỉ ALB `target-type: ip` |
| **Karpenter** | Karpenter tự chọn instance phù hợp với Pod đang Pending | Cluster lớn, nhiều loại workload, Spot | Xem [EKS nâng cao](04-eks-nang-cao.md) |
| **EKS Auto Mode** | AWS chạy Karpenter, LB controller, EBS CSI, VPC CNI... **thay bạn** | Muốn EKS "ít phải vận hành" nhất | Phí quản lý cộng thêm trên giá EC2 (bên thứ ba ước ~10–12%) (cập nhật: 12/2026) |

### Phiên bản & vòng đời

| | Thời gian | Giá control plane |
|---|---|---|
| **Standard support** | 14 tháng kể từ khi EKS phát hành bản đó | 0.10 USD/giờ |
| **Extended support** | 12 tháng tiếp theo (bật mặc định) | **0.60 USD/giờ** (+0.50) |
| Hết extended support | EKS **tự nâng cấp** lên bản cũ nhất còn hỗ trợ | — |

Kubernetes ra 3 bản minor mỗi năm → bạn sẽ phải **nâng cấp cluster khoảng 1 lần mỗi 4–6 tháng**. Xem bản đang được hỗ trợ:

```bash
aws eks describe-cluster-versions --query 'clusterVersions[].[clusterVersion,versionStatus,endOfStandardSupportDate]' --output table
```

> ⚠️ **Cảnh báo:** Quên nâng cấp = hoá đơn control plane **tăng gấp 6** khi vào extended support. Trang chính thức: [Kubernetes version lifecycle on EKS](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html). Ví dụ trong sách dùng `1.35` — kiểm tra lại bản mới nhất trước khi tạo cluster (cập nhật: 12/2026).

### Mạng: VPC CNI & quy hoạch IP

Mỗi Pod nhận **một IP thật của VPC** (từ subnet của node). Hệ quả:

- Security Group, NACL, VPC Flow Logs, ALB `target-type: ip` đều thấy Pod như một máy bình thường.
- **Hết IP trong subnet = Pod Pending.** Subnet `/24` (251 IP) đầy rất nhanh. Lab dùng private subnet `/20` (4,091 IP).
- Số Pod tối đa trên mỗi node bị giới hạn bởi số ENI × số IP/ENI của instance type. Ví dụ t3.medium mặc định chỉ chạy được **17 Pod**.

**Prefix delegation** (lab đã bật qua `ENABLE_PREFIX_DELEGATION=true`): mỗi slot IP trên ENI nhận cả dải `/28` (16 IP) → t3.medium chạy được ~110 Pod. Cần subnet còn nhiều dải `/28` liên tục.

| Vấn đề | Giải pháp |
|---|---|
| Subnet hết IP | Subnet lớn (`/19`, `/20`) ngay từ đầu; thêm secondary CIDR `100.64.0.0/10` + custom networking |
| Node chạy ít Pod | Prefix delegation |
| Pod cần Security Group riêng (vd chỉ Pod này được vào RDS) | Security Groups for Pods |

### IAM: hai chiều khác nhau

```mermaid
flowchart LR
    subgraph "Người / CI → Kubernetes API"
      H[IAM role<br/>SSO, CI] -->|access entry +<br/>access policy| K8S[Quyền trong cluster]
    end
    subgraph "Pod → AWS API"
      POD[Pod] --> SA[ServiceAccount]
      SA -->|Pod Identity association| ROLE[IAM role] --> AWSAPI[S3, Secrets Manager...]
    end
```

**① Ai được gọi `kubectl`** — **Access entries** (cách mới, thay cho ConfigMap `aws-auth`):

| | `aws-auth` ConfigMap (cũ) | **Access entries** (mới) |
|---|---|---|
| Quản lý ở đâu | YAML trong cluster | EKS API (Console, CLI, Terraform) |
| Lỡ tay sửa sai | Có thể khoá cả admin ra ngoài | Không, vì nằm ngoài cluster |
| Quyền | Map vào group RBAC tự định nghĩa | Access policy có sẵn (`AmazonEKSClusterAdminPolicy`, `AmazonEKSAdminPolicy`, `AmazonEKSEditPolicy`, `AmazonEKSViewPolicy`) hoặc group RBAC |
| Chế độ | `CONFIG_MAP` | `API` (khuyến nghị) hoặc `API_AND_CONFIG_MAP` (để chuyển dần) |

```bash
aws eks create-access-entry --cluster-name demo-eks \
  --principal-arn arn:aws:iam::123456789012:role/DevTeam
aws eks associate-access-policy --cluster-name demo-eks \
  --principal-arn arn:aws:iam::123456789012:role/DevTeam \
  --policy-arn arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy \
  --access-scope type=namespace,namespaces=demo
```

**② Pod được gọi AWS API gì** — **EKS Pod Identity** (khuyến nghị) hoặc IRSA:

| | **IRSA** (IAM Roles for Service Accounts) | **EKS Pod Identity** |
|---|---|---|
| Cơ chế | OIDC provider của cluster + annotation trên ServiceAccount | Add-on `eks-pod-identity-agent` + association (cluster, namespace, SA → role) |
| Trust policy của role | Gắn chặt OIDC URL của từng cluster | Chung một principal `pods.eks.amazonaws.com` → **dùng lại role cho nhiều cluster** |
| Tạo cluster mới | Phải sửa trust policy | Chỉ tạo association mới |
| Chạy được trên | EKS, Fargate, K8s tự dựng | EKS trên EC2 (Fargate chưa hỗ trợ — kiểm tra lại) (cập nhật: 12/2026) |

> 📝 **Thi:** "Pod cần đọc S3 với quyền tối thiểu" → **gắn IAM role cho ServiceAccount** (Pod Identity / IRSA), **không** gắn quyền vào node role (mọi Pod trên node sẽ có quyền đó).

### Add-ons

EKS quản lý vòng đời của các thành phần hệ thống qua **EKS add-ons**:

| Add-on | Làm gì |
|---|---|
| `vpc-cni` | Cấp IP VPC cho Pod |
| `coredns` | DNS nội bộ cluster |
| `kube-proxy` | Định tuyến tới Service |
| `eks-pod-identity-agent` | Cấp credential cho Pod Identity |
| `metrics-server` | CPU/memory của Pod cho HPA và `kubectl top` |
| `aws-ebs-csi-driver` | PersistentVolume trên EBS |
| `amazon-cloudwatch-observability` | Container Insights + Fluent Bit |

AWS Load Balancer Controller **không phải** EKS add-on (trừ khi dùng Auto Mode) — cài bằng Helm.

## Sơ đồ

Kiến trúc lab:

```mermaid
flowchart TB
    U((User)) --> ALB
    subgraph VPC["VPC 10.20.0.0/16 — 3 AZ"]
      subgraph Pub["Public subnets /24"]
        ALB[ALB<br/>k8s-demo-...]
        NAT[NAT Gateway]
      end
      subgraph Priv["Private subnets /20"]
        subgraph NG["Managed node group (t3.medium × 2)"]
          P1[Pod demo-web]
          P2[Pod demo-web]
          LBC[aws-load-balancer-controller]
          MS[metrics-server]
        end
      end
    end
    ALB -->|target-type ip| P1
    ALB --> P2
    LBC -.tạo / cập nhật.-> ALB
    NG -->|pull image| ECR[(ECR demo-web)]
    NG --> NAT
    CP[EKS control plane] --- NG
```

## Thực hành

### Bước 0 — Công cụ

```bash
# macOS
brew install kubectl eksctl helm
# Linux: xem https://kubernetes.io/docs/tasks/tools/ và https://eksctl.io/installation/

kubectl version --client
eksctl version
helm version
```

> 💡 **Mẹo:** `kubectl` chỉ được lệch **±1 minor** so với cluster. Cài thêm `k9s` (giao diện terminal) và `kubectx`/`kubens` để đổi cluster/namespace nhanh.

### Bước 1A — Tạo cluster bằng eksctl (nhanh nhất)

`cluster.yaml`:

```yaml
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig
metadata:
  name: demo-eks
  region: ap-northeast-1
  version: "1.35"

accessConfig:
  authenticationMode: API

iam:
  podIdentityAssociations:
    - namespace: kube-system
      serviceAccountName: aws-load-balancer-controller
      createServiceAccount: true
      wellKnownPolicies:
        awsLoadBalancerController: true

addons:
  - name: vpc-cni
    configurationValues: '{"env":{"ENABLE_PREFIX_DELEGATION":"true"}}'
  - name: coredns
  - name: kube-proxy
  - name: eks-pod-identity-agent
  - name: metrics-server

managedNodeGroups:
  - name: default
    instanceType: t3.medium
    minSize: 1
    desiredCapacity: 2
    maxSize: 4
    privateNetworking: true
```

```bash
eksctl create cluster -f cluster.yaml     # ~15–20 phút, eksctl tạo cả VPC (CloudFormation)
kubectl get nodes -o wide
```

eksctl tạo mọi thứ bằng CloudFormation stack `eksctl-demo-eks-*` — xem trong Console **CloudFormation**.

### Bước 1B — Tạo cluster bằng Terraform (cách dùng trong công ty)

Code đầy đủ: [`examples/eks/terraform`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/eks/terraform). Dùng module cộng đồng `terraform-aws-modules/vpc` và `terraform-aws-modules/eks` (v21):

```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
      configuration_values = jsonencode({
        env = { ENABLE_PREFIX_DELEGATION = "true", WARM_PREFIX_TARGET = "1" }
      })
    }
    eks-pod-identity-agent = { before_compute = true }
    metrics-server         = {}
  }

  eks_managed_node_groups = {
    default = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["t3.medium"]
      min_size       = 1
      desired_size   = 2
      max_size       = 4
    }
  }
}

# Quyền IAM cho AWS Load Balancer Controller qua Pod Identity
module "aws_lb_controller_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name                            = "${var.cluster_name}-aws-lbc"
  attach_aws_lb_controller_policy = true

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}
```

Điểm đáng chú ý:

- `before_compute = true`: cài VPC CNI và Pod Identity agent **trước** khi node group tạo xong, tránh node khởi động với cấu hình CNI cũ.
- Subnet được gắn tag `kubernetes.io/role/elb = 1` (public) và `kubernetes.io/role/internal-elb = 1` (private) — LB Controller dựa vào tag này để chọn subnet cho ALB.
- `endpoint_public_access_cidrs`: giới hạn ai gọi được Kubernetes API. Production thường tắt public endpoint, truy cập qua VPN / bastion SSM.

```bash
cd examples/eks/terraform
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply          # ~15 phút
aws eks update-kubeconfig --region ap-northeast-1 --name demo-eks
kubectl get nodes
```

> 💡 **Mẹo:** Đừng để Terraform quản lý **cả cluster lẫn tài nguyên bên trong cluster** (Helm release, manifest) trong cùng một state — khi destroy hoặc thay cluster, provider `kubernetes`/`helm` mất kết nối và state bị kẹt. Tách thành 2 lớp: Terraform cho hạ tầng, Helm/Argo CD cho phần trong cluster ([EKS nâng cao](04-eks-nang-cao.md)).

**Biến thể EKS Auto Mode** — không cần node group, LB controller, metrics, EBS CSI:

```hcl
module "eks" {
  # ...
  compute_config = {
    enabled    = true
    node_pools = ["general-purpose", "system"]
  }
}
```

Với Auto Mode, IngressClass dùng controller `eks.amazonaws.com/alb` có sẵn; bỏ qua Bước 3 (cài LB Controller bằng Helm). Kiểm tra tên input của module ở [Registry](https://registry.terraform.io/modules/terraform-aws-modules/eks/aws/latest) trước khi dùng (cập nhật: 12/2026).

### Bước 2 — kubectl cơ bản

```bash
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods -A                      # mọi namespace
kubectl get deploy,svc,ing -n demo
kubectl describe pod <pod> -n demo       # xem Events khi có lỗi
kubectl logs -f deploy/demo-web -n demo
kubectl exec -it deploy/demo-web -n demo -- sh
kubectl top pods -n demo                 # cần metrics-server
kubectl port-forward svc/demo-web 8080:80 -n demo   # thử app không cần ALB
kubectl explain deployment.spec.strategy # tài liệu ngay trong terminal
kubectl get events -n demo --sort-by=.lastTimestamp
```

### Bước 3 — Cài AWS Load Balancer Controller

Quyền IAM đã được cấp qua Pod Identity ở bước 1 (eksctl hoặc Terraform). Chỉ còn cài Helm chart:

```bash
helm repo add eks https://aws.github.io/eks-charts && helm repo update

VPC_ID=$(aws eks describe-cluster --name demo-eks --query cluster.resourcesVpcConfig.vpcId --output text)

helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=demo-eks \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set region=ap-northeast-1 \
  --set vpcId=$VPC_ID

kubectl -n kube-system rollout status deploy/aws-load-balancer-controller
kubectl get ingressclass          # phải thấy "alb"
```

> Nếu dùng eksctl với `createServiceAccount: true`, đặt `serviceAccount.create=false`.

### Bước 4 — Deploy app mẫu

Manifest đầy đủ: [`examples/eks/k8s`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/eks/k8s). Image là `demo-web` đã push lên ECR ở [chương ECR](../06-ecs/02-ecr.md) — node role có sẵn quyền `AmazonEC2ContainerRegistryReadOnly` nên không cần cấu hình pull secret.

**Deployment** — tương đương task definition + ECS service:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: demo-web
  namespace: demo
spec:
  replicas: 2
  selector:
    matchLabels:
      app.kubernetes.io/name: demo-web
  strategy:
    type: RollingUpdate
    rollingUpdate: { maxSurge: 1, maxUnavailable: 0 }   # như minimumHealthyPercent=100
  template:
    metadata:
      labels:
        app.kubernetes.io/name: demo-web
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000        # image dùng "USER node" → phải khai UID dạng số
      containers:
        - name: web
          image: <ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1
          ports:
            - name: http
              containerPort: 3000
          envFrom:
            - configMapRef: { name: demo-web-config }
          resources:
            requests: { cpu: 100m, memory: 128Mi }   # scheduler dựa vào requests để xếp Pod
            limits:   { memory: 256Mi }              # vượt → OOMKilled
          readinessProbe:                            # chưa ready → không nhận traffic
            httpGet: { path: /health, port: http }
          livenessProbe:                             # fail liên tục → restart container
            httpGet: { path: /health, port: http }
            initialDelaySeconds: 10
```

**Service + Ingress**:

```yaml
apiVersion: v1
kind: Service
metadata: { name: demo-web, namespace: demo }
spec:
  selector: { app.kubernetes.io/name: demo-web }
  ports: [{ name: http, port: 80, targetPort: http }]
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: demo-web
  namespace: demo
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/healthcheck-path: /health
    alb.ingress.kubernetes.io/group.name: demo      # nhiều Ingress dùng chung 1 ALB
spec:
  ingressClassName: alb
  rules:
    - http:
        paths:
          - path: /
            pathType: Prefix
            backend: { service: { name: demo-web, port: { name: http } } }
```

Áp dụng:

```bash
cd examples/eks/k8s
sed -i.bak "s/<ACCOUNT_ID>/$(aws sts get-caller-identity --query Account --output text)/" 02-deployment.yaml

kubectl apply -f 00-namespace.yaml -f 01-configmap.yaml -f 02-deployment.yaml \
  -f 03-service.yaml -f 04-ingress.yaml -f 05-hpa.yaml -f 06-pdb.yaml

kubectl -n demo rollout status deploy/demo-web
kubectl -n demo get ingress demo-web -w      # chờ ADDRESS: k8s-demo-xxxx.ap-northeast-1.elb.amazonaws.com (~2–3 phút)
```

**HTTPS**: thêm vào annotations (chứng chỉ ACM cùng region — xem [CloudFront & ACM](../03-networking/05-cloudfront-acm.md)):

```yaml
alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}, {"HTTPS": 443}]'
alb.ingress.kubernetes.io/certificate-arn: arn:aws:acm:ap-northeast-1:<ACCOUNT_ID>:certificate/<id>
alb.ingress.kubernetes.io/ssl-redirect: "443"
```

Rồi tạo bản ghi Route 53 alias trỏ vào DNS của ALB (hoặc cài **ExternalDNS** để tự tạo từ Ingress).

**Rolling update** sang bản mới:

```bash
kubectl -n demo set image deploy/demo-web web=<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v2
kubectl -n demo rollout status deploy/demo-web
kubectl -n demo rollout history deploy/demo-web
kubectl -n demo rollout undo deploy/demo-web         # rollback về revision trước
```

### Bước 5 — HPA (tự scale theo CPU)

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata: { name: demo-web, namespace: demo }
spec:
  scaleTargetRef: { apiVersion: apps/v1, kind: Deployment, name: demo-web }
  minReplicas: 2
  maxReplicas: 10
  metrics:
    - type: Resource
      resource: { name: cpu, target: { type: Utilization, averageUtilization: 60 } }
```

`averageUtilization: 60` tính theo **`requests.cpu`** (100m) — không có `requests` thì HPA không hoạt động.

```bash
kubectl -n demo get hpa -w
# Tạo tải từ một Pod tạm
kubectl -n demo run load --rm -it --image=busybox:1.36 --restart=Never -- \
  sh -c 'while true; do wget -q -O- http://demo-web >/dev/null; done'
```

> ⚠️ HPA chỉ thêm **Pod**. Hết chỗ trên node → Pod `Pending`. Cần thêm node tự động bằng **Cluster Autoscaler** hoặc **Karpenter** ([EKS nâng cao](04-eks-nang-cao.md)), hoặc dùng Auto Mode.

### Bước 6 — ConfigMap, Secret & Secrets Manager

**ConfigMap** cho cấu hình thường:

```bash
kubectl -n demo create configmap demo-web-config --from-literal=APP_ENV=dev --dry-run=client -o yaml
```

**Secret** của Kubernetes chỉ được **base64**, ai có quyền `get secret` trong namespace đều đọc được. EKS mã hoá etcd bằng KMS (envelope encryption, bật mặc định từ 2025 — kiểm tra lại) nhưng không thay được quản lý secret tập trung. Hai cách lấy secret từ Secrets Manager:

| | **External Secrets Operator (ESO)** | **Secrets Store CSI Driver + AWS provider** |
|---|---|---|
| Cơ chế | Đồng bộ Secrets Manager / Parameter Store → **Secret K8s** | Mount secret thành **file** trong Pod (tuỳ chọn sync thành Secret) |
| App đọc | Biến môi trường hoặc file | File |
| Cập nhật khi đổi | Theo `refreshInterval` | Rotation polling |
| Phổ biến | Rất phổ biến, hợp GitOps | Khi không muốn secret nằm trong etcd |

Cài ESO và dùng Pod Identity (role đã tạo trong Terraform: `external_secrets_pod_identity`):

```bash
helm repo add external-secrets https://charts.external-secrets.io
helm upgrade --install external-secrets external-secrets/external-secrets \
  -n external-secrets --create-namespace \
  --set serviceAccount.name=external-secrets

aws secretsmanager create-secret --name demo/eks/web \
  --secret-string '{"THIRD_PARTY_KEY":"sk_test_123"}'

kubectl apply -f examples/eks/k8s/07-external-secret.yaml
kubectl -n demo get externalsecret demo-web-secret     # STATUS: SecretSynced
kubectl -n demo get secret demo-web-secret -o jsonpath='{.data.THIRD_PARTY_KEY}' | base64 -d
```

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata: { name: demo-web-secret, namespace: demo }
spec:
  refreshInterval: 1h
  secretStoreRef: { kind: ClusterSecretStore, name: aws-secrets-manager }
  target: { name: demo-web-secret }
  data:
    - secretKey: THIRD_PARTY_KEY
      remoteRef: { key: demo/eks/web, property: THIRD_PARTY_KEY }
```

Rồi thêm vào Deployment: `envFrom: [{ secretRef: { name: demo-web-secret } }]`. Nguyên tắc tổ chức cấu hình theo môi trường xem [Quản lý cấu hình & biến môi trường](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md).

### Bước 7 — Log & metric

```bash
# Container Insights + Fluent Bit gửi log Pod lên CloudWatch Logs
aws eks create-addon --cluster-name demo-eks --addon-name amazon-cloudwatch-observability
```

Node role (hoặc Pod Identity của add-on) cần policy `CloudWatchAgentServerPolicy`. Log nằm ở log group `/aws/containerinsights/demo-eks/application`. Truy vấn bằng Logs Insights như ở chương [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md).

Bật thêm **control plane logging** (API server, audit, authenticator) khi cần điều tra ai đã làm gì:

```bash
aws eks update-cluster-config --name demo-eks \
  --logging '{"clusterLogging":[{"types":["api","audit","authenticator"],"enabled":true}]}'
```

### Bước 8 — Nâng cấp cluster

```mermaid
flowchart LR
    A[Đọc release notes<br/>API bị gỡ] --> B[Quét manifest<br/>kubent / pluto<br/>EKS upgrade insights]
    B --> C[Upgrade control plane<br/>+1 minor mỗi lần]
    C --> D[Upgrade add-ons<br/>vpc-cni, coredns, kube-proxy]
    D --> E[Upgrade node group<br/>rolling, tôn trọng PDB]
    E --> F[Upgrade Helm chart<br/>LB controller, ESO...]
    F --> G[Kiểm tra app]
```

```bash
aws eks list-insights --cluster-name demo-eks --filter kubernetesVersions=1.36   # EKS cảnh báo API sắp bị gỡ
# Terraform: đổi kubernetes_version = "1.36" → terraform apply (control plane rồi node group)
# eksctl:
eksctl upgrade cluster --name demo-eks --version 1.36 --approve
eksctl update addon --cluster demo-eks --name vpc-cni
eksctl upgrade nodegroup --cluster demo-eks --name default --kubernetes-version 1.36
```

- Control plane chỉ lên **một minor mỗi lần** và **không hạ cấp được**.
- Node được lệch tối đa vài minor so với control plane, nhưng nên nâng ngay sau.
- **PodDisruptionBudget** (`06-pdb.yaml`) giữ app luôn có Pod chạy khi node bị drain.
- Cách an toàn nhất cho production: **blue/green cluster** — dựng cluster mới, chuyển traffic dần qua Route 53 weighted.

## Kiểm tra kết quả

```bash
ALB=$(kubectl -n demo get ingress demo-web -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -s http://$ALB/health          # {"status":"ok"}
for i in $(seq 1 6); do curl -s http://$ALB/ | grep -o 'demo-web-[a-z0-9-]*' | head -1; done   # hostname đổi giữa các Pod

kubectl -n demo get pods -o wide    # Pod rải trên nhiều node / AZ
kubectl -n demo get hpa
aws elbv2 describe-target-health --target-group-arn \
  $(aws elbv2 describe-target-groups --query 'TargetGroups[?contains(TargetGroupName, `demo`)].TargetGroupArn | [0]' --output text)
```

Target group phải có target là **IP của Pod**, trạng thái `healthy`.

### Xử lý lỗi thường gặp

| Triệu chứng | Nguyên nhân hay gặp | Cách kiểm tra / sửa |
|---|---|---|
| `ImagePullBackOff` / `ErrImagePull` | Sai tên image/tag; node role thiếu quyền ECR; node ở private subnet không có NAT/VPC endpoint; image arm64 chạy trên node amd64 | `kubectl describe pod` → Events. Build `--platform linux/amd64` |
| `CrashLoopBackOff` | App crash khi start: thiếu env, sai port, liveness probe quá gắt | `kubectl logs <pod> --previous`; tăng `initialDelaySeconds` |
| `CreateContainerConfigError` | ConfigMap/Secret được tham chiếu không tồn tại; `runAsNonRoot` với image có user dạng tên | `kubectl describe pod` |
| `Pending` — `Insufficient cpu/memory` | Hết tài nguyên trên node | Giảm `requests`, thêm node, cài Karpenter/Cluster Autoscaler |
| `Pending` — `failed to assign an IP address` | **Subnet hết IP** hoặc node hết slot ENI | Prefix delegation, subnet lớn hơn, secondary CIDR |
| `OOMKilled` (exit 137) | Vượt `limits.memory` | Tăng limit, sửa leak |
| Ingress không có ADDRESS | LB Controller chưa cài / thiếu quyền IAM; subnet thiếu tag `kubernetes.io/role/elb` | `kubectl -n kube-system logs deploy/aws-load-balancer-controller` |
| ALB trả **503** | Target group trống: Service selector không khớp label Pod, hoặc Pod chưa Ready | `kubectl -n demo get endpoints demo-web` |
| ALB trả **502/504** | Sai `targetPort`; SG của node/Pod chặn ALB; app timeout | Kiểm tra port, SG cluster cho phép từ SG của ALB |
| `kubectl`: `You must be logged in to the server (Unauthorized)` | IAM principal chưa có access entry | `aws sts get-caller-identity`; tạo access entry |

## Dọn dẹp tài nguyên

> ⚠️ **Thứ tự rất quan trọng.** ALB và security group do LB Controller tạo **không nằm trong Terraform/eksctl**. Xoá cluster trước → controller chết → ALB **mồ côi**, vẫn tính tiền, và VPC không xoá được (`DependencyViolation`).

```bash
# 1. Xoá Ingress (và Service type LoadBalancer) TRƯỚC
kubectl delete ingress --all -A
kubectl get svc -A | grep LoadBalancer        # phải trống
# chờ ALB "k8s-..." biến mất
aws elbv2 describe-load-balancers --query 'LoadBalancers[?starts_with(LoadBalancerName, `k8s-`)].LoadBalancerName'

# 2. Gỡ app và các chart
kubectl delete ns demo
helm uninstall external-secrets -n external-secrets
helm uninstall aws-load-balancer-controller -n kube-system

# 3. Xoá cluster
cd examples/eks/terraform && terraform destroy      # hoặc: eksctl delete cluster -f cluster.yaml

# 4. Secret & image
aws secretsmanager delete-secret --secret-id demo/eks/web --force-delete-without-recovery
```

Kiểm tra lại: EC2 → Load Balancers, Target Groups, Security Groups có tiền tố `k8s-`; VPC → NAT Gateways; EC2 → Volumes (PersistentVolume EBS không tự xoá nếu `reclaimPolicy: Retain`).

## Ghi nhớ cho kỳ thi

- **ECS hay EKS?** Đề nhấn "đã dùng Kubernetes on-prem", "di chuyển workload Kubernetes", "công cụ mã nguồn mở của hệ sinh thái K8s", "multi-cloud" → **EKS**. Nhấn "ít vận hành nhất", "đơn giản" và không nhắc K8s → **ECS Fargate**.
- **EKS Anywhere / EKS Hybrid Nodes** = chạy EKS trên hạ tầng on-prem.
- Pod cần quyền AWS → **IRSA / Pod Identity** gắn với ServiceAccount, không dùng node role.
- Quyền người dùng vào cluster → **access entries** (mới) thay cho `aws-auth` ConfigMap.
- Pod Pending vì không đủ node → **Cluster Autoscaler / Karpenter**; Pod cần thêm bản sao → **HPA**; Pod cần thêm CPU/RAM → **VPA**.
- Log của Pod lên CloudWatch → **Container Insights / Fluent Bit (DaemonSet)**.
- Không muốn quản lý node → **Fargate profile** hoặc **EKS Auto Mode**.
- Version hết standard support → **extended support tốn thêm phí**, rồi bị tự nâng cấp.
- **CKA/CKAD:** thi thực hành trên terminal — luyện `kubectl create ... --dry-run=client -o yaml`, `kubectl explain`, debug Pod, RBAC, NetworkPolicy, PersistentVolume.

## Câu hỏi ôn tập

**1.** Một công ty đang chạy hàng chục microservice trên Kubernetes tự dựng ở data center, dùng nhiều Helm chart và operator mã nguồn mở. Họ muốn chuyển lên AWS với ít thay đổi nhất. Chọn gì?

<details><summary>Đáp án</summary>

**Amazon EKS** — tương thích Kubernetes chuẩn, giữ nguyên Helm chart, operator, manifest. ECS buộc phải viết lại toàn bộ định nghĩa triển khai.
</details>

**2.** Pod của ứng dụng cần ghi vào một S3 bucket. Cách cấp quyền nào đúng nguyên tắc least privilege?

<details><summary>Đáp án</summary>

Tạo IAM role chỉ có quyền trên bucket đó, gắn với **ServiceAccount** của ứng dụng qua **EKS Pod Identity** (hoặc IRSA). Gắn quyền vào node role sẽ khiến mọi Pod trên node đều ghi được vào bucket.
</details>

**3.** Sau khi tăng `replicas` lên 30, nhiều Pod ở trạng thái `Pending` với sự kiện `failed to assign an IP address to container`. Node vẫn còn CPU và RAM. Nguyên nhân và cách khắc phục?

<details><summary>Đáp án</summary>

VPC CNI cấp IP thật của VPC cho mỗi Pod: subnet đã hết IP hoặc node hết slot IP trên ENI. Bật **prefix delegation**, dùng subnet lớn hơn hoặc thêm **secondary CIDR** (custom networking).
</details>

**4.** Bạn chạy `terraform destroy` cho cluster EKS nhưng bị lỗi `DependencyViolation` khi xoá VPC, và hoá đơn vẫn có phí ALB. Chuyện gì đã xảy ra?

<details><summary>Đáp án</summary>

ALB và security group do **AWS Load Balancer Controller** tạo từ Ingress không nằm trong Terraform state. Phải **xoá Ingress / Service LoadBalancer trước** khi xoá cluster, để controller dọn ALB. Giờ phải xoá ALB, target group, SG `k8s-*` thủ công rồi destroy lại.
</details>

**5.** Một cluster EKS chạy phiên bản đã hết standard support 3 tháng. Điều gì xảy ra với chi phí và cluster?

<details><summary>Đáp án</summary>

Cluster ở **extended support**: phí control plane tăng từ 0.10 lên **0.60 USD/giờ**. Hết 12 tháng extended support, EKS **tự động nâng cấp** lên phiên bản cũ nhất còn được hỗ trợ — có thể làm hỏng workload dùng API đã bị gỡ.
</details>
