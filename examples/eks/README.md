# examples/eks — App mẫu trên Amazon EKS

Code đi kèm chương **EKS & Kubernetes cơ bản** và **EKS nâng cao** (`src/12-devops-chuyen-sau/03-eks-co-ban.md`, `04-eks-nang-cao.md`).

```
eks/
├── terraform/   # VPC 3 AZ + EKS (managed node group, access entries, add-ons) + Pod Identity
├── k8s/         # Manifest thuần: namespace, configmap, deployment, service, ingress (ALB), hpa, pdb, external-secret
├── helm/        # Chart demo-web, values theo môi trường (dev / prd)
└── argocd/      # AppProject, Application, app-of-apps cho GitOps
```

> ⚠️ **Chi phí:** EKS control plane 0.10 USD/giờ (~73 USD/tháng) + 2 node t3.medium + NAT Gateway + ALB ≈ **0.4–0.5 USD/giờ** ở Tokyo (cập nhật: 12/2026). Làm xong lab thì dọn ngay theo thứ tự ở cuối file.

## Yêu cầu

- `aws` CLI v2, `terraform` ≥ 1.10, `kubectl` (lệch tối đa ±1 minor với cluster), `helm` 3
- Image `demo-web` đã push lên ECR (xem chương ECR)

## Chạy

```bash
# 1. Hạ tầng (~15 phút)
cd terraform
cp terraform.tfvars.example terraform.tfvars   # sửa endpoint_public_access_cidrs = IP của bạn
terraform init && terraform apply
$(terraform output -raw configure_kubectl)
kubectl get nodes

# 2. AWS Load Balancer Controller (quyền IAM đã có qua Pod Identity)
helm repo add eks https://aws.github.io/eks-charts && helm repo update
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=$(terraform output -raw cluster_name) \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set region=ap-northeast-1 \
  --set vpcId=$(terraform output -raw vpc_id)

# 3a. Deploy bằng manifest thuần (sửa <ACCOUNT_ID> trong 02-deployment.yaml trước)
cd ../k8s
kubectl apply -f 00-namespace.yaml -f 01-configmap.yaml -f 02-deployment.yaml \
  -f 03-service.yaml -f 04-ingress.yaml -f 05-hpa.yaml -f 06-pdb.yaml
kubectl -n demo get ingress demo-web -w   # chờ cột ADDRESS có DNS của ALB

# 3b. Hoặc deploy bằng Helm
cd ../helm
helm upgrade --install demo-web demo-web -n demo --create-namespace \
  -f demo-web/values-dev.yaml --set image.repository=<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web \
  --set image.tag=v1 --set ingress.host=
```

`07-external-secret.yaml` cần External Secrets Operator — cách cài ở chương EKS cơ bản.

## Dọn dẹp (đúng thứ tự!)

```bash
# 1. Xoá Ingress / Service type LoadBalancer TRƯỚC → controller xoá ALB/NLB nó đã tạo
kubectl delete ingress --all -A
helm uninstall demo-web -n demo 2>/dev/null || true
# Chờ ALB biến mất
aws elbv2 describe-load-balancers --query 'LoadBalancers[?starts_with(LoadBalancerName, `k8s-`)].LoadBalancerName'

# 2. Gỡ controller, rồi destroy hạ tầng
helm uninstall aws-load-balancer-controller -n kube-system
cd terraform && terraform destroy
```

Nếu destroy trước khi xoá Ingress, ALB và security group do controller tạo **không nằm trong Terraform state** → VPC không xoá được (`DependencyViolation`) và ALB tiếp tục tính tiền.
