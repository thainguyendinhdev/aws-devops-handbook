# Tự động hoá vận hành & xử lý sự cố

> **Mục tiêu:**
> - Dùng **Systems Manager** (Automation, State Manager, Inventory, Maintenance Windows, OpsCenter) để vận hành đội máy và service không cần thao tác tay
> - Phát hiện cấu hình sai bằng **AWS Config** và **tự sửa** (auto-remediation)
> - Xây luồng **phát hiện → cảnh báo → tự xử lý** bằng EventBridge, CloudWatch alarm action, Lambda
> - Tổ chức **on-call, runbook, post-incident review**; kiểm chứng độ bền bằng **Fault Injection Service (FIS)**
>
> **Liên quan chứng chỉ:** **DOP** (domain *Incident and Event Response*, *Configuration Management and IaC*), **SOA/CloudOps**, SCS
> **Chi phí lab:** AWS Config khoảng 0.003 USD/configuration item + 0.001 USD/rule evaluation; SSM Automation có free tier theo số bước; FIS khoảng 0.10 USD/action-phút; EventBridge, SNS email gần như miễn phí ở mức lab (cập nhật: 12/2026)

Các chương [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md) và [Bảo mật](../09-van-hanh-bao-mat/04-bao-mat.md) giúp bạn **thấy** vấn đề. Chương này trả lời câu hỏi tiếp theo: **ai làm gì khi có vấn đề**, và phần nào để máy tự làm.

## Khái niệm

### Bản đồ: phát hiện → quyết định → hành động

```mermaid
flowchart LR
    subgraph Detect[Phát hiện]
      CWA[CloudWatch alarm]
      CFG[AWS Config rule<br/>NON_COMPLIANT]
      GD[GuardDuty finding]
      HE[AWS Health event]
      EV[Sự kiện dịch vụ<br/>ECS task stopped,<br/>ASG launch failed...]
    end
    subgraph Route[Định tuyến]
      EB((EventBridge))
    end
    subgraph Act[Hành động]
      AUTO[SSM Automation<br/>runbook]
      LMB[Lambda]
      EC2A[EC2 action<br/>recover / reboot]
      SNS[SNS → email / chat<br/>/ PagerDuty]
      OPS[OpsCenter<br/>OpsItem]
    end
    CWA --> EC2A
    CWA --> SNS
    CWA --> EB
    CFG -->|remediation| AUTO
    CFG --> EB
    GD --> EB
    HE --> EB
    EV --> EB
    EB --> AUTO
    EB --> LMB
    EB --> SNS
    EB --> OPS
    SNS --> HUMAN([Người trực on-call<br/>theo runbook])
```

| Mức tự động | Ví dụ | Khi nào dùng |
|---|---|---|
| **Chỉ cảnh báo** | ALB 5xx tăng → báo Slack | Nguyên nhân đa dạng, cần người phán đoán |
| **Cảnh báo + gợi ý runbook** | Alarm kèm link runbook, OpsItem có sẵn bước xử lý | Phần lớn sự cố production |
| **Tự xử lý có điều kiện** | Instance lỗi phần cứng → recover; disk đầy → dọn log | Nguyên nhân rõ, hành động an toàn, lặp lại nhiều |
| **Tự xử lý hoàn toàn** | Bucket bị public → bật Block Public Access ngay | Vi phạm chính sách, hành động không ảnh hưởng người dùng |

### AWS Systems Manager cho vận hành

| Tính năng | Làm gì | Ví dụ |
|---|---|---|
| **Automation** | Chạy **runbook** nhiều bước gọi API AWS / script, có phê duyệt, rollback | Restart service, tạo AMI, khoanh vùng instance bị xâm nhập |
| **Run Command** | Chạy lệnh một lần trên nhiều instance | Xem ở [chương SSM](../04-ec2/05-ssm.md) |
| **State Manager** | Giữ instance luôn ở **trạng thái mong muốn** (association chạy định kỳ) | Luôn cài CloudWatch Agent, luôn bật SSM Agent bản mới |
| **Inventory** | Thu thập phần mềm, package, cấu hình trên instance | "Máy nào còn OpenSSL bản lỗi?" |
| **Patch Manager** | Vá OS theo baseline | Xem [chương SSM](../04-ec2/05-ssm.md) |
| **Maintenance Windows** | Khung giờ cho phép chạy việc có thể gây gián đoạn | Patch + reboot thứ Bảy 02:00 |
| **OpsCenter** | Nơi tập trung **OpsItem** (việc vận hành cần xử lý), gắn tài nguyên liên quan + runbook | Alarm tạo OpsItem, người trực bấm chạy runbook |
| **Change Manager** | Quy trình xin / duyệt thay đổi | ⚠️ **Không nhận khách hàng mới từ 07/11/2025** — xem bên dưới |

> ⚠️ **Thay đổi dịch vụ (cập nhật: 12/2026):** AWS ngừng nhận khách hàng mới cho **Systems Manager Incident Manager** và **Change Manager** từ **07/11/2025** ([Incident Manager](https://docs.aws.amazon.com/incident-manager/latest/userguide/incident-manager-availability-change.html), [Change Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/change-manager-availability-change.html)). Account đã bật vẫn dùng được nhưng không có tính năng mới. AWS khuyên dùng **OpsCenter** cho sự cố vận hành, **CloudWatch investigations + incident report** cho phân tích sự cố, và giải pháp đối tác (PagerDuty, Jira Service Management…) cho paging / on-call. Đề thi cũ có thể vẫn nhắc Incident Manager — hiểu nó làm gì (response plan, escalation, contact, runbook) là đủ.

### AWS Config

| Khái niệm | Ý nghĩa |
|---|---|
| **Configuration recorder** | Ghi lại cấu hình của tài nguyên (configuration item) mỗi khi thay đổi |
| **Config rule** | Kiểm tra tài nguyên có tuân thủ không: **managed rule** (AWS viết sẵn, hơn 400 rule) hoặc **custom rule** (Lambda / Guard) |
| **Trigger** | *Configuration change* (khi tài nguyên đổi) hoặc *Periodic* (1, 3, 6, 12, 24 giờ) |
| **Remediation** | Gắn rule với **SSM Automation document**, chạy tay hoặc **tự động** khi NON_COMPLIANT |
| **Conformance pack** | Bộ nhiều rule + remediation triển khai một lần (CIS, PCI DSS, Operational Best Practices…) |
| **Aggregator** | Gom kết quả Config của nhiều account / region về một account |
| **Advanced query** | SQL trên cấu hình hiện tại: "liệt kê mọi EBS chưa mã hoá" |

> 📝 **Thi:** Config **không ngăn** thay đổi, nó **phát hiện** (detective) và có thể **sửa sau**. Muốn **chặn trước** → SCP, IAM, permission boundary (preventive). Muốn **biết ai đã đổi** → CloudTrail; muốn **biết cấu hình lúc trước trông thế nào** → Config timeline.

### EventBridge: trung tâm định tuyến sự kiện

Hầu như mọi dịch vụ AWS phát sự kiện vào **default event bus**. Một rule = *pattern* (lọc sự kiện) + *target* (Lambda, SSM Automation, SNS, SQS, Step Functions, ECS task…).

| Nguồn | `detail-type` hay dùng | Phản ứng điển hình |
|---|---|---|
| `aws.ecs` | `ECS Task State Change`, `ECS Deployment State Change` | Báo khi task chết bất thường / deployment rollback |
| `aws.guardduty` | `GuardDuty Finding` | Khoanh vùng EC2, vô hiệu access key |
| `aws.config` | `Config Rules Compliance Change` | Tạo ticket, báo kênh security |
| `aws.health` | `AWS Health Event` | Báo bảo trì / sự cố AWS ảnh hưởng tài nguyên của bạn |
| `aws.autoscaling` | `EC2 Instance Launch Unsuccessful` | Báo thiếu capacity / lỗi launch template |
| `aws.cloudwatch` | `CloudWatch Alarm State Change` | Gọi runbook khi alarm chuyển ALARM |
| `aws.ssm` | `Parameter Store Change` | Deploy lại khi config đổi (xem [chương cấu hình](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md)) |

### AWS Health

- **Health Dashboard – Your account health**: sự kiện AWS ảnh hưởng **tài nguyên của bạn** (bảo trì EC2 theo lịch, instance retirement, RDS bảo trì, sự cố dịch vụ ở region).
- **Organizational view**: xem sự kiện của **mọi account** trong Organization từ management account / delegated admin.
- Sự kiện Health luôn được gửi vào EventBridge → tự động hoá được. **Health API** (truy vấn bằng code) yêu cầu gói Support cấp Business trở lên *(kiểm tra lại gói hỗ trợ hiện hành)*.

### Fault Injection Service (FIS) & Resilience Hub

**Chaos engineering** = cố ý gây lỗi có kiểm soát để chứng minh hệ thống tự phục hồi như thiết kế, trước khi lỗi thật xảy ra.

| Khái niệm FIS | Ý nghĩa |
|---|---|
| **Experiment template** | Kịch bản: target nào, action gì, trong bao lâu |
| **Action** | Ví dụ `aws:ecs:stop-task`, `aws:ec2:stop-instances`, `aws:rds:failover-db-cluster`, `aws:network:disrupt-connectivity`, `aws:ecs:task-cpu-stress` |
| **Target** | Tài nguyên bị tác động, chọn theo tag / ARN / tham số, có thể chọn `PERCENT(50)` hoặc `COUNT(1)` |
| **Stop condition** | CloudWatch alarm — kêu là **dừng thí nghiệm ngay** (rào chắn an toàn) |
| **Scenario library** | Kịch bản soạn sẵn, ví dụ **AZ Availability: Power Interruption** (dừng instance trong 1 AZ, chặn tạo mới, failover RDS/ElastiCache, mặc định 30 phút sự cố + 30 phút phục hồi), **Cross-Region: Connectivity** |

**Resilience Hub** đánh giá ứng dụng (định nghĩa từ CloudFormation / Terraform state / tag) so với mục tiêu **RTO/RPO**, chỉ ra điểm yếu và gợi ý alarm, SOP, thí nghiệm FIS.

### Quy trình xử lý sự cố

```mermaid
flowchart LR
    D[Phát hiện<br/>alarm / người dùng báo] --> T[Phân loại<br/>SEV1 / SEV2 / SEV3]
    T --> M[Giảm thiểu<br/>rollback, scale, failover]
    M --> R[Khôi phục<br/>xác nhận bình thường]
    R --> P[Post-incident review<br/>không đổ lỗi]
    P --> A[Action items<br/>alarm, runbook, code, test]
    A -.ngăn tái diễn.-> D
```

| Mức | Định nghĩa (ví dụ) | Phản hồi |
|---|---|---|
| **SEV1** | Toàn bộ người dùng không dùng được / mất dữ liệu | Gọi on-call ngay, mở kênh sự cố, cập nhật mỗi 30 phút |
| **SEV2** | Một tính năng chính lỗi, hoặc chậm nghiêm trọng | On-call xử lý trong giờ, báo stakeholder |
| **SEV3** | Ảnh hưởng nhỏ, có cách khác | Ticket, xử lý trong sprint |

Nguyên tắc: **giảm thiểu trước, tìm nguyên nhân sau** — rollback về revision trước nhanh hơn debug trên production.

## Sơ đồ

Những gì lab sẽ dựng cho app mẫu chạy trên ECS (`demo-prd-cluster` / `demo-prd-web` từ [lab Terraform ECS](../07-terraform/06-lab-ecs-full.md)):

```mermaid
flowchart TB
    subgraph Rules
      R1[Config rule<br/>s3-bucket-public-read-prohibited]
      R2[EventBridge<br/>ECS task STOPPED bất thường]
      R3[EventBridge<br/>AWS Health EC2/ECS/RDS]
      R4[EventBridge<br/>GuardDuty finding EC2]
      R5[Alarm<br/>StatusCheckFailed_System]
    end
    R1 -->|auto-remediation| A1[SSM: ConfigureS3BucketPublicAccessBlock]
    R2 --> SNS[(SNS demo-oncall)]
    R3 --> SNS
    R4 --> L1[Lambda: isolate instance]
    L1 --> SNS
    R5 -->|ec2:recover| EC2[(EC2)]
    R5 --> SNS
    FIS[FIS: dừng 50% task] -.stop condition.-> AL[Alarm RunningTaskCount < 1]
```

## Thực hành

### 1. SSM Automation: chạy runbook có sẵn và tự viết runbook

**Runbook AWS viết sẵn** (hơn 300 document `AWS-*`, `AWSSupport-*`, `AWSConfigRemediation-*`):

```bash
# Tìm runbook
aws ssm list-documents --filters Key=DocumentType,Values=Automation Key=Owner,Values=Amazon \
  --query 'DocumentIdentifiers[?contains(Name, `Restart`)].Name' --output table

# Restart một instance, có theo dõi từng bước
EXEC_ID=$(aws ssm start-automation-execution --document-name AWS-RestartEC2Instance \
  --parameters InstanceId=i-0123456789abcdef0 --query AutomationExecutionId --output text)
aws ssm get-automation-execution --automation-execution-id $EXEC_ID \
  --query 'AutomationExecution.[AutomationExecutionStatus,StepExecutions[].[StepName,StepStatus]]'
```

Một số runbook hay dùng: `AWS-RestartEC2Instance`, `AWS-CreateImage`, `AWS-UpdateLinuxAmi`, `AWSSupport-TroubleshootSSH`, `AWSSupport-ExecuteEC2Rescue`, `AWSSupport-TroubleshootECSTaskFailedToStart`, `AWS-ECSRunTask`.

**Tự viết runbook** — restart service ECS an toàn và báo kết quả. Lưu thành `Demo-RestartEcsService.yaml`:

```yaml
schemaVersion: '0.3'
description: |
  Force new deployment cho một ECS service, chờ rollout xong và báo SNS.
  Dùng khi: task bị treo, cần nạp lại secret/config.
assumeRole: '{{ AutomationAssumeRole }}'
parameters:
  ClusterName:
    type: String
    default: demo-prd-cluster
  ServiceName:
    type: String
    default: demo-prd-web
  TopicArn:
    type: String
  AutomationAssumeRole:
    type: AWS::IAM::Role::Arn
mainSteps:
  - name: ForceNewDeployment
    action: aws:executeAwsApi
    inputs:
      Service: ecs
      Api: UpdateService
      cluster: '{{ ClusterName }}'
      service: '{{ ServiceName }}'
      forceNewDeployment: true
  - name: WaitForRollout
    action: aws:waitForAwsResourceProperty
    timeoutSeconds: 900
    onFailure: step:NotifyFailure
    inputs:
      Service: ecs
      Api: DescribeServices
      cluster: '{{ ClusterName }}'
      services:
        - '{{ ServiceName }}'
      PropertySelector: '$.services[0].deployments[0].rolloutState'
      DesiredValues:
        - COMPLETED
  - name: NotifySuccess
    action: aws:executeAwsApi
    isEnd: true
    inputs:
      Service: sns
      Api: Publish
      TopicArn: '{{ TopicArn }}'
      Message: 'Restart {{ ServiceName }} thành công (execution {{ automation:EXECUTION_ID }})'
  - name: NotifyFailure
    action: aws:executeAwsApi
    isEnd: true
    inputs:
      Service: sns
      Api: Publish
      TopicArn: '{{ TopicArn }}'
      Message: 'Restart {{ ServiceName }} THẤT BẠI hoặc quá 15 phút — kiểm tra deployment / circuit breaker'
```

```bash
aws ssm create-document --name Demo-RestartEcsService --document-type Automation \
  --document-format YAML --content file://Demo-RestartEcsService.yaml

aws ssm start-automation-execution --document-name Demo-RestartEcsService \
  --parameters TopicArn=$TOPIC_ARN,AutomationAssumeRole=$AUTOMATION_ROLE_ARN
```

Role `AutomationAssumeRole` (trust `ssm.amazonaws.com`) cần `ecs:UpdateService`, `ecs:DescribeServices`, `sns:Publish`.

> 💡 **Mẹo:** Runbook có bước `aws:approve` để chờ người duyệt trước bước nguy hiểm (ví dụ failover DB). Lịch sử mọi lần chạy nằm trong **Automation → Executions** — đây chính là bằng chứng audit "ai đã làm gì lúc sự cố".

### 2. State Manager, Inventory, Maintenance Window

```bash
# Luôn cập nhật SSM Agent mỗi 14 ngày trên mọi instance có tag Env=prd
aws ssm create-association --name AWS-UpdateSSMAgent --association-name demo-update-agent \
  --targets Key=tag:Env,Values=prd --schedule-expression "rate(14 days)"

# Bật Inventory cho mọi managed instance (thu thập mỗi 12 giờ)
aws ssm create-association --name AWS-GatherSoftwareInventory --association-name demo-inventory \
  --targets Key=InstanceIds,Values='*' --schedule-expression "rate(12 hours)" \
  --parameters applications=Enabled,awsComponents=Enabled,networkConfig=Enabled,services=Enabled

# Hỏi Inventory: máy nào cài openssl, bản nào?
aws ssm list-inventory-entries --instance-id i-0123456789abcdef0 --type-name AWS:Application \
  --filters Key=Name,Values=openssl,Type=BeginWith
```

Maintenance Window (Console: **Systems Manager → Change Management → Maintenance Windows → Create**): lịch `cron(0 2 ? * SAT *)`, thời lượng 3 giờ, dừng nhận task mới 1 giờ trước khi kết thúc → đăng ký target (tag `Env=prd`) → đăng ký task `AWS-RunPatchBaseline` với `Operation=Install`, **concurrency 1 / error threshold 1** để vá lần lượt từng máy.

### 3. AWS Config: phát hiện S3 public và tự sửa

**Console:**

1. **AWS Config → Settings**: bật recorder (lab: chỉ ghi `AWS::S3::Bucket` để rẻ), chọn bucket S3 lưu snapshot.
2. **Rules → Add rule → AWS managed** → `s3-bucket-public-read-prohibited` → **Save**.
3. Mở rule → **Actions → Manage remediation**:
   - Remediation method: **Automatic**, retries 3 / 60 giây
   - Action: `AWSConfigRemediation-ConfigureS3BucketPublicAccessBlock`
   - Resource ID parameter: `BucketName`
   - `AutomationAssumeRole`: role có `s3:PutBucketPublicAccessBlock`
4. Thử: tạo bucket `demo-public-test-<random>`, tắt Block Public Access, thêm bucket policy cho `"Principal": "*"` đọc object → vài phút sau rule báo **NON_COMPLIANT** → remediation chạy → Block Public Access được bật lại.

**Terraform** (đã validate với provider v6):

```hcl
resource "aws_config_config_rule" "s3_public_read" {
  name = "s3-bucket-public-read-prohibited"
  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_PUBLIC_READ_PROHIBITED"
  }
}

resource "aws_iam_role" "remediation" {
  name               = "demo-config-remediation"
  assume_role_policy = data.aws_iam_policy_document.ssm_assume.json # trust ssm.amazonaws.com
}

resource "aws_iam_role_policy" "remediation" {
  role = aws_iam_role.remediation.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutBucketPublicAccessBlock", "s3:GetBucketPublicAccessBlock"]
      Resource = "arn:aws:s3:::*"
    }]
  })
}

resource "aws_config_remediation_configuration" "s3_public_read" {
  config_rule_name = aws_config_config_rule.s3_public_read.name
  target_type      = "SSM_DOCUMENT"
  target_id        = "AWSConfigRemediation-ConfigureS3BucketPublicAccessBlock"
  automatic        = true

  maximum_automatic_attempts = 3
  retry_attempt_seconds      = 60

  parameter {
    name         = "AutomationAssumeRole"
    static_value = aws_iam_role.remediation.arn
  }
  parameter {
    name           = "BucketName"
    resource_value = "RESOURCE_ID"
  }
}
```

(Configuration recorder + delivery channel cần tạo trước — `aws_config_configuration_recorder`, `aws_config_delivery_channel`, `aws_config_configuration_recorder_status`.)

**Truy vấn nâng cao** trên toàn account:

```bash
aws configservice select-resource-config --expression "
  SELECT resourceId, configuration.volumeType, configuration.encrypted
  WHERE resourceType = 'AWS::EC2::Volume' AND configuration.encrypted = false"
```

> 💡 **Mẹo:** Ở công ty nhiều account: bật Config bằng **Control Tower** hoặc **StackSets**, dùng **conformance pack** triển khai cho cả Organization và **aggregator** ở account security/audit ([Multi-account](../10-nang-cao/02-multi-account.md)).

### 4. EventBridge → SNS: báo khi ECS task chết bất thường

ECS tự khởi động lại task chết, nên nếu chỉ nhìn số task bạn có thể không biết app **đang crash liên tục**. Rule dưới bắt mọi task dừng vì container chính thoát hoặc không khởi động được:

```hcl
resource "aws_cloudwatch_event_rule" "ecs_task_failed" {
  name = "demo-ecs-task-failed"
  event_pattern = jsonencode({
    source        = ["aws.ecs"]
    "detail-type" = ["ECS Task State Change"]
    detail = {
      clusterArn = ["arn:aws:ecs:ap-northeast-1:${data.aws_caller_identity.current.account_id}:cluster/demo-prd-cluster"]
      lastStatus = ["STOPPED"]
      stopCode   = ["EssentialContainerExited", "TaskFailedToStart"]
    }
  })
}

resource "aws_cloudwatch_event_target" "ecs_task_failed" {
  rule = aws_cloudwatch_event_rule.ecs_task_failed.name
  arn  = aws_sns_topic.oncall.arn

  input_transformer {
    input_paths = {
      group  = "$.detail.group"
      reason = "$.detail.stoppedReason"
      task   = "$.detail.taskArn"
    }
    input_template = "\"[ECS] Task <task> (<group>) dừng: <reason>\""
  }
}
```

SNS topic cần **resource policy** cho phép `events.amazonaws.com` publish. Rule tương tự cho `aws.health` (lọc `service = ["EC2","ECS","RDS","ELASTICLOADBALANCING"]`) giúp bạn biết trước lịch bảo trì của AWS.

> ⚠️ **Cảnh báo:** Deploy bản lỗi có thể sinh hàng chục sự kiện mỗi phút. Với kênh chat, đặt rule gửi vào **SQS/Lambda gom nhóm** hoặc dựa vào **deployment circuit breaker** + sự kiện `ECS Deployment State Change` (`SERVICE_DEPLOYMENT_FAILED`) thay vì báo từng task.

### 5. GuardDuty finding → Lambda khoanh vùng EC2

Pattern: chỉ finding mức cao liên quan EC2.

```json
{
  "source": ["aws.guardduty"],
  "detail-type": ["GuardDuty Finding"],
  "detail": {
    "severity": [{ "numeric": [">=", 7] }],
    "resource": { "resourceType": ["Instance"] }
  }
}
```

Lambda (Python 3.13) — đổi security group sang SG cô lập (không inbound/outbound), tạo snapshot để điều tra, gắn tag, báo SNS:

```python
import os, boto3

ec2 = boto3.client("ec2")
sns = boto3.client("sns")
ISOLATION_SG = os.environ["ISOLATION_SG_ID"]   # SG không có rule nào, cùng VPC
TOPIC_ARN = os.environ["TOPIC_ARN"]

def handler(event, context):
    detail = event["detail"]
    instance_id = detail["resource"]["instanceDetails"]["instanceId"]
    finding = f'{detail["type"]} (severity {detail["severity"]})'

    inst = ec2.describe_instances(InstanceIds=[instance_id])["Reservations"][0]["Instances"][0]

    # 1. Gỡ khỏi Auto Scaling trước (nếu có) để ASG không thay thế và xoá mất bằng chứng — làm tay hoặc thêm autoscaling:DetachInstances
    # 2. Cô lập mạng: thay toàn bộ SG của mọi ENI
    for eni in inst["NetworkInterfaces"]:
        ec2.modify_network_interface_attribute(
            NetworkInterfaceId=eni["NetworkInterfaceId"], Groups=[ISOLATION_SG])

    # 3. Snapshot các volume để forensic
    for bdm in inst.get("BlockDeviceMappings", []):
        ec2.create_snapshot(
            VolumeId=bdm["Ebs"]["VolumeId"],
            Description=f"forensic {instance_id} {detail['id']}",
            TagSpecifications=[{"ResourceType": "snapshot",
                                "Tags": [{"Key": "Forensic", "Value": instance_id}]}])

    # 4. Đánh dấu
    ec2.create_tags(Resources=[instance_id], Tags=[
        {"Key": "SecurityStatus", "Value": "isolated"},
        {"Key": "GuardDutyFinding", "Value": detail["id"]}])

    sns.publish(TopicArn=TOPIC_ARN, Subject="[SECURITY] EC2 isolated",
                Message=f"{instance_id} đã bị cô lập do {finding}. Không terminate — giữ để điều tra.")
    return {"isolated": instance_id}
```

Role của Lambda cần `ec2:DescribeInstances`, `ec2:ModifyNetworkInterfaceAttribute`, `ec2:CreateSnapshot`, `ec2:CreateTags`, `sns:Publish`.

> 📝 **Thi:** Câu hỏi "tự động phản ứng với GuardDuty finding" → **EventBridge rule → Lambda / SSM Automation**. Không terminate instance ngay — **cô lập + snapshot** để giữ bằng chứng.

### 6. CloudWatch alarm action: EC2 tự phục hồi

| Action | Khi nào | ARN |
|---|---|---|
| **Recover** | `StatusCheckFailed_System` (lỗi phần cứng / host AWS) — chuyển instance sang host khác, giữ ID, IP private, EBS | `arn:aws:automate:<region>:ec2:recover` |
| **Reboot** | `StatusCheckFailed_Instance` (OS treo) | `arn:aws:automate:<region>:ec2:reboot` |
| **Stop / Terminate** | Instance dev chạy không tải (CPU < 2% trong 6 giờ) | `...:ec2:stop`, `...:ec2:terminate` |
| **SSM Automation / OpsItem** | Chạy runbook / tạo OpsItem khi alarm | ARN của Automation document / `arn:aws:ssm:<region>:<account>:opsitem:<severity>` |

```hcl
resource "aws_cloudwatch_metric_alarm" "ec2_recover" {
  alarm_name          = "demo-ec2-system-check-recover"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed_System"
  dimensions          = { InstanceId = var.web_instance_id }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  alarm_actions = [
    "arn:aws:automate:ap-northeast-1:ec2:recover",
    aws_sns_topic.oncall.arn,
  ]
}
```

Phần lớn instance thế hệ mới đã bật **simplified automatic recovery** mặc định; alarm vẫn hữu ích để được báo và để áp dụng cho instance không hỗ trợ. Instance trong **ASG** thì không cần — ASG tự thay instance unhealthy.

### 7. FIS: chứng minh service ECS tự phục hồi

Giả thuyết: *"Nếu mất 50% task của `demo-prd-web`, ALB vẫn phục vụ, ECS khởi động lại đủ task trong 2 phút, tỉ lệ lỗi < 1%."*

```hcl
# Alarm làm rào chắn: nếu không còn task nào đang chạy → dừng thí nghiệm
resource "aws_cloudwatch_metric_alarm" "service_unhealthy" {
  alarm_name          = "demo-prd-web-running-tasks-low"
  namespace           = "ECS/ContainerInsights"
  metric_name         = "RunningTaskCount"
  dimensions          = { ClusterName = "demo-prd-cluster", ServiceName = "demo-prd-web" }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
}

resource "aws_fis_experiment_template" "stop_half_tasks" {
  description = "Dừng 50% task của demo-prd-web"
  role_arn    = aws_iam_role.fis.arn # trust fis.amazonaws.com, quyền ecs:StopTask/DescribeTasks/ListTasks

  stop_condition {
    source = "aws:cloudwatch:alarm"
    value  = aws_cloudwatch_metric_alarm.service_unhealthy.arn
  }

  target {
    name           = "web-tasks"
    resource_type  = "aws:ecs:task"
    selection_mode = "PERCENT(50)"
    parameters = {
      cluster = "demo-prd-cluster"
      service = "demo-prd-web"
    }
  }

  action {
    name      = "stop-tasks"
    action_id = "aws:ecs:stop-task"
    target {
      key   = "Tasks"
      value = "web-tasks"
    }
  }
}
```

(Alarm dựa trên Container Insights — bật Container Insights cho cluster trước.)

```bash
# Chạy thí nghiệm, đồng thời bắn tải nhẹ vào ALB để đo tỉ lệ lỗi
TEMPLATE_ID=$(aws fis list-experiment-templates \
  --query "experimentTemplates[?tags.Name=='demo-fis-stop-half-tasks'].id | [0]" --output text)
aws fis start-experiment --experiment-template-id $TEMPLATE_ID

for i in $(seq 1 300); do
  curl -s -o /dev/null -w '%{http_code}\n' http://$ALB_DNS/health; sleep 0.5
done | sort | uniq -c
```

Kết quả mong đợi: hầu hết `200`; nếu thấy nhiều `502/503` → kiểm tra **deregistration delay**, health check interval, `minimumHealthyPercent`, số task tối thiểu (2 task ở 2 AZ).

**Kịch bản AZ Availability: Power Interruption** (Console: **FIS → Scenario library**) mô phỏng mất điện một AZ: dừng instance, chặn tạo capacity mới trong AZ đó, failover RDS/ElastiCache. Chạy ở **staging** trước, chỉ đưa lên production khi đã có stop condition và kế hoạch rollback rõ ràng.

### 8. Runbook on-call cho app demo

Mỗi alarm quan trọng nên trỏ tới một runbook như dưới (để trong repo `docs/runbooks/`, link vào `alarm_description`):

```markdown
# Runbook: demo-prd-web — ALB 5xx cao

**Alarm:** demo-prd-alb-5xx (HTTPCode_Target_5XX_Count > 50 trong 5 phút)
**Mức:** SEV2 (SEV1 nếu > 50% request lỗi)
**Dashboard:** CloudWatch → Dashboards → demo-prd

## 1. Xác nhận (2 phút)
- [ ] Mở `https://app.example.com/health` — có trả 200 không?
- [ ] Dashboard: 5xx đến từ **target** (app) hay **ELB** (không có target khoẻ)?
- [ ] Có deploy nào trong 30 phút qua? (`aws ecs describe-services ... --query 'services[0].deployments'`)

## 2. Giảm thiểu (ưu tiên trước khi tìm nguyên nhân)
| Tình huống | Hành động |
|---|---|
| Vừa deploy | Rollback: `aws ecs update-service --cluster demo-prd-cluster --service demo-prd-web --task-definition demo-prd-web:<revision trước>` |
| Task bị OOM / CPU 100% | Tăng desired count: `aws ecs update-service ... --desired-count 6` |
| DB quá tải (CPU > 90%, connections max) | Bật chế độ bảo trì / giảm worker; xem Performance Insights |
| Phụ thuộc bên ngoài lỗi | Bật feature flag tắt tính năng (AppConfig) |
| Task treo, không rõ lý do | Chạy runbook SSM `Demo-RestartEcsService` |

## 3. Chẩn đoán
- Logs Insights (`/ecs/demo-prd-web`):
  `fields @timestamp, @message | filter @message like /ERROR|Exception/ | sort @timestamp desc | limit 50`
- Task dừng gần đây: `aws ecs list-tasks --desired-status STOPPED ...` → `describe-tasks` xem `stoppedReason`
- Vào container: `aws ecs execute-command ... --command "sh"`

## 4. Kết thúc
- [ ] 5xx về mức bình thường ≥ 15 phút
- [ ] Ghi timeline vào ticket sự cố
- [ ] Lên lịch post-incident review trong 3 ngày làm việc
```

**Post-incident review (không đổ lỗi):** timeline (phát hiện lúc nào, ai phản ứng, mỗi hành động), tác động (bao nhiêu người dùng, bao lâu), nguyên nhân gốc (dùng **5 Whys**), điều gì đã tốt / chưa tốt, action item có người phụ trách và hạn. **CloudWatch investigations** có thể tự gom telemetry và sinh **incident report** (kèm 5 Whys, từ 10–11/2025) làm bản nháp — vẫn cần người kiểm tra lại *(cập nhật: 12/2026)*.

## Kiểm tra kết quả

```bash
# Config rule và trạng thái remediation
aws configservice describe-compliance-by-config-rule --config-rule-names s3-bucket-public-read-prohibited
aws configservice describe-remediation-execution-status --config-rule-name s3-bucket-public-read-prohibited

# Rule EventBridge đã được kích hoạt bao nhiêu lần (metric của EventBridge)
aws cloudwatch get-metric-statistics --namespace AWS/Events --metric-name TriggeredRules \
  --dimensions Name=RuleName,Value=demo-ecs-task-failed \
  --start-time $(date -u -v-1H +%FT%TZ) --end-time $(date -u +%FT%TZ) --period 300 --statistics Sum

# Thử rule ECS: dừng tay 1 task → phải nhận email
aws ecs stop-task --cluster demo-prd-cluster --task <task-arn> --reason "test on-call"
```

> 💡 Dừng tay bằng `stop-task` cho `stopCode = UserInitiated`, không khớp pattern ở trên. Để test, tạm thêm `"UserInitiated"` vào `stopCode` rồi bỏ đi; hoặc deploy một image chủ ý thoát với exit code 1.

Lịch sử thí nghiệm FIS: `aws fis list-experiments --query 'experiments[].[id,state.status,state.reason]'`.

## Dọn dẹp tài nguyên

```bash
aws configservice delete-remediation-configuration --config-rule-name s3-bucket-public-read-prohibited
aws configservice delete-config-rule --config-rule-name s3-bucket-public-read-prohibited
aws configservice stop-configuration-recorder --configuration-recorder-name default   # nếu chỉ bật cho lab
aws ssm delete-association --association-id <id>      # demo-update-agent, demo-inventory
aws ssm delete-document --name Demo-RestartEcsService
aws events remove-targets --rule demo-ecs-task-failed --ids <target-id> && aws events delete-rule --name demo-ecs-task-failed
aws fis delete-experiment-template --id $TEMPLATE_ID
```

Hoặc `terraform destroy`. Xoá bucket `demo-public-test-*` và snapshot có tag `Forensic` nếu đã tạo khi thử. **Configuration recorder** của Config tính tiền theo số thay đổi được ghi — tắt nếu không dùng.

## Ghi nhớ cho kỳ thi

- Tự sửa cấu hình sai → **Config rule + remediation (SSM Automation)**; triển khai cho nhiều account → **conformance pack** + **aggregator** / StackSets.
- Config = **phát hiện**; SCP / IAM = **ngăn chặn**; CloudTrail = **ai làm**.
- Phản ứng với sự kiện dịch vụ (GuardDuty, Health, ECS, ASG) → **EventBridge rule → Lambda / SSM Automation / SNS**.
- Runbook nhiều bước, có duyệt, có audit → **SSM Automation**; giữ cấu hình định kỳ → **State Manager**; danh sách phần mềm → **Inventory**; khung giờ vá → **Maintenance Window**.
- EC2 lỗi phần cứng → alarm `StatusCheckFailed_System` + action **recover**; OS treo → **reboot**.
- Kiểm chứng khả năng phục hồi → **FIS** (có **stop condition** bằng alarm); đánh giá so với RTO/RPO → **Resilience Hub**.
- **Incident Manager** và **Change Manager** không nhận khách hàng mới từ 11/2025 → **OpsCenter**, CloudWatch investigations, đối tác.
- Sự cố: **giảm thiểu trước** (rollback, scale), tìm nguyên nhân sau; post-incident review **không đổ lỗi**.

| Tình huống trong đề DOP | Đáp án thường đúng |
|---|---|
| Bucket bị public phải tự đóng trong vài phút | Config managed rule + automatic remediation |
| Báo cho team khi có lịch bảo trì EC2 | EventBridge rule `aws.health` → SNS |
| Instance bị xâm nhập phải được cách ly tự động | GuardDuty → EventBridge → Lambda đổi SG + snapshot |
| Đảm bảo mọi instance luôn cài agent X | State Manager association |
| Chạy patch hàng tuần không làm sập service | Maintenance Window + Patch Manager, concurrency thấp, ASG/ALB |
| Kiểm tra app chịu được mất 1 AZ | FIS scenario AZ Power Interruption, stop condition |
| Gom compliance của 50 account về một chỗ | Config aggregator (delegated admin) |
| Thay đổi trái phép security group cần được revert | Config rule (`restricted-ssh`…) + remediation, hoặc EventBridge (CloudTrail API call) → Lambda |

## Câu hỏi ôn tập

**1.** Công ty yêu cầu: bất kỳ security group nào mở cổng 22 cho `0.0.0.0/0` phải được tự động gỡ rule trong vòng vài phút, và có báo cáo tuân thủ cho 30 account. Giải pháp?

<details><summary>Đáp án</summary>

Managed rule **`restricted-ssh`** (Config) + **automatic remediation** bằng SSM document `AWS-DisablePublicAccessForSecurityGroup` (hoặc runbook tự viết). Triển khai bằng **conformance pack ở cấp Organization**, xem tổng hợp qua **Config aggregator** ở account audit.
</details>

**2.** Service ECS liên tục có task bị dừng và khởi động lại nhưng số task "running" vẫn đủ, nên không alarm nào kêu. Làm sao biết sớm?

<details><summary>Đáp án</summary>

**EventBridge rule** cho `ECS Task State Change` với `lastStatus = STOPPED` và `stopCode` = `EssentialContainerExited` / `TaskFailedToStart` → SNS. Với deploy lỗi, dùng **deployment circuit breaker** và sự kiện `ECS Deployment State Change`.
</details>

**3.** Đội vận hành muốn một quy trình restart ứng dụng gồm: kiểm tra health, drain khỏi ALB, restart, chờ healthy, báo Slack, có người duyệt ở production và lưu lịch sử. Dùng gì?

<details><summary>Đáp án</summary>

**SSM Automation runbook** tự viết (các bước `aws:executeAwsApi`, `aws:waitForAwsResourceProperty`, `aws:approve`), mỗi lần chạy được lưu trong Automation executions (và CloudTrail).
</details>

**4.** GuardDuty phát hiện EC2 đang liên lạc với máy chủ command-and-control. Yêu cầu: phản ứng tự động, giữ được bằng chứng. Phương án nào **sai**?

- A. EventBridge → Lambda thay SG bằng SG cô lập
- B. EventBridge → Lambda tạo snapshot EBS
- C. EventBridge → Lambda terminate instance ngay lập tức
- D. Gỡ instance khỏi Auto Scaling group trước khi cô lập

<details><summary>Đáp án</summary>

**C.** Terminate làm mất bằng chứng (bộ nhớ, đĩa). Cách đúng là cô lập mạng, snapshot, gỡ khỏi ASG để ASG không thay thế/xoá nó, rồi điều tra.
</details>

**5.** Một EC2 đơn lẻ (không thuộc ASG) chạy phần mềm license gắn với instance ID. Làm sao tự phục hồi khi host vật lý của AWS hỏng mà không đổi instance ID?

<details><summary>Đáp án</summary>

CloudWatch alarm trên **`StatusCheckFailed_System`** với action **EC2 recover** (`arn:aws:automate:<region>:ec2:recover`) — instance chuyển sang host mới, giữ instance ID, IP private, EBS, metadata.
</details>

**6.** Trước khi go-live, CTO muốn bằng chứng rằng hệ thống vẫn phục vụ khi mất một AZ, và thí nghiệm phải tự dừng nếu tỉ lệ lỗi vượt ngưỡng. Dùng gì?

<details><summary>Đáp án</summary>

**AWS FIS** với kịch bản **AZ Availability: Power Interruption** (scenario library), đặt **stop condition** là CloudWatch alarm trên tỉ lệ 5xx / số task khoẻ. Chạy ở staging trước.
</details>

**7.** Team muốn được báo trước khi AWS lên lịch retire một EC2 hoặc bảo trì RDS, cho tất cả account trong Organization. Giải pháp?

<details><summary>Đáp án</summary>

Bật **organizational view của AWS Health**, tạo **EventBridge rule** nguồn `aws.health` (ở từng account, hoặc gom về account trung tâm qua cross-account event bus) → SNS / chat.
</details>

**8.** Security team cần biết "cấu hình của security group `sg-123` trông thế nào vào lúc 3 giờ sáng hôm qua và ai đã sửa nó". Hai dịch vụ nào?

<details><summary>Đáp án</summary>

**AWS Config** (configuration timeline — cấu hình tại thời điểm đó) + **CloudTrail** (API call `AuthorizeSecurityGroupIngress`… — ai, lúc nào, từ IP nào).
</details>
