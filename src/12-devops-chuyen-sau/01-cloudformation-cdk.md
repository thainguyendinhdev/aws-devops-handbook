# CloudFormation & CDK

> **Mục tiêu:**
> - Đọc và viết được template CloudFormation: Parameters, Mappings, Conditions, Resources, Outputs, intrinsic functions
> - Cập nhật stack an toàn bằng **change set**, phát hiện **drift**, bảo vệ dữ liệu bằng **DeletionPolicy** / **stack policy**
> - Biết khi nào dùng **nested stack**, **cross-stack export**, **StackSets**, **custom resource**, **cfn-init / cfn-signal**
> - Viết hạ tầng bằng **CDK (TypeScript)**: deploy VPC + ECS Fargate + ALB cho app mẫu chỉ với khoảng 60 dòng code
>
> **Liên quan chứng chỉ:** **DOP** (domain *Configuration Management & IaC*), **SOA** (deployment & provisioning), DVA, SAA
> **Chi phí lab:** Lab 1 (EC2 t3.micro) gần như miễn phí với Free Tier. Lab 2 và 3 (ALB + Fargate) ~0.04 USD/giờ. CloudFormation và CDK không tính phí (trừ hook / extension bên thứ ba) (cập nhật: 12/2026)

Bạn đã học Terraform ở [Phần VII](../07-terraform/01-gioi-thieu.md). CloudFormation giải cùng một bài toán (*Infrastructure as Code*) nhưng là dịch vụ của chính AWS: **state do AWS giữ**, không cần S3 backend, rollback tự động, tích hợp sâu với Organizations, Service Catalog, Control Tower. Đề DOP và SOA hỏi CloudFormation rất nhiều, kể cả khi công ty bạn dùng Terraform.

## Khái niệm

### Template, stack, change set

| Khái niệm | Là gì | Tương đương Terraform |
|---|---|---|
| **Template** | File YAML/JSON mô tả tài nguyên | Các file `.tf` |
| **Stack** | Một lần triển khai template, quản lý vòng đời của các tài nguyên bên trong | Một root module + state |
| **Change set** | Bản xem trước các thay đổi trước khi áp dụng | `terraform plan` |
| **Drift** | Tài nguyên bị sửa tay khác với template | `terraform plan` thấy thay đổi ngoài ý muốn |
| **StackSet** | Một template triển khai lên nhiều account / region | Không có sẵn (phải tự lặp provider / pipeline) |
| **Export / ImportValue** | Chia sẻ output giữa các stack | `terraform_remote_state` / data source |
| **Nested stack** | Stack con được gọi từ stack cha | Module |

### Cấu trúc template

```yaml
AWSTemplateFormatVersion: "2010-09-09"
Description: Mô tả ngắn
Metadata: {}        # tuỳ chọn: giao diện Console, cfn-init (khi đặt trong resource)
Parameters: {}      # đầu vào khi tạo / cập nhật stack
Rules: {}           # kiểm tra tổ hợp tham số
Mappings: {}        # bảng tra cố định (theo region, theo env…)
Conditions: {}      # điều kiện true/false để bật tắt tài nguyên
Transform: []       # macro: AWS::Serverless-2016-10-31 (SAM), AWS::LanguageExtensions
Resources: {}       # BẮT BUỘC — phần duy nhất không thể thiếu
Outputs: {}         # giá trị xuất ra, có thể Export cho stack khác
```

Ví dụ rút gọn từ [`examples/cloudformation/vpc-ec2.yaml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cloudformation/vpc-ec2.yaml):

```yaml
Parameters:
  Env:
    Type: String
    Default: dev
    AllowedValues: [dev, stg, prd]
  LatestAmiId:            # đọc AMI mới nhất từ SSM public parameter
    Type: AWS::SSM::Parameter::Value<AWS::EC2::Image::Id>
    Default: /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64

Mappings:
  EnvConfig:
    dev: { RootVolumeGiB: 8 }
    prd: { RootVolumeGiB: 30 }

Conditions:
  IsPrd: !Equals [!Ref Env, prd]

Resources:
  PublicSubnetA:
    Type: AWS::EC2::Subnet
    Properties:
      VpcId: !Ref Vpc
      AvailabilityZone: !Select [0, !GetAZs ""]
      CidrBlock: !Select [0, !Cidr [!Ref VpcCidr, 4, 8]]

  WebInstance:
    Type: AWS::EC2::Instance
    Properties:
      ImageId: !Ref LatestAmiId
      InstanceType: !If [IsPrd, t3.small, t3.micro]

Outputs:
  VpcId:
    Value: !Ref Vpc
    Export:
      Name: !Sub ${ProjectName}-${Env}-VpcId
```

### Intrinsic functions hay dùng

| Hàm | Trả về | Ví dụ |
|---|---|---|
| `!Ref` | Parameter → giá trị; resource → ID chính (VPC ID, tên bucket…) | `!Ref Vpc` → `vpc-0abc…` |
| `!GetAtt` | Thuộc tính khác của resource | `!GetAtt LoadBalancer.DNSName` |
| `!Sub` | Chuỗi có chèn biến | `!Sub arn:aws:s3:::${Bucket}/*` |
| `!Join` / `!Split` | Nối / tách chuỗi | `!Join [",", [!Ref A, !Ref B]]` |
| `!Select` | Lấy phần tử trong list | `!Select [0, !GetAZs ""]` |
| `!GetAZs` | Danh sách AZ của region | `!GetAZs ""` |
| `!Cidr` | Chia CIDR thành các subnet | `!Cidr [10.0.0.0/16, 4, 8]` → 4 subnet /24 |
| `!FindInMap` | Tra bảng Mappings | `!FindInMap [EnvConfig, !Ref Env, RootVolumeGiB]` |
| `!If` / `!Equals` / `!And` / `!Or` / `!Not` | Điều kiện | `!If [IsPrd, 2, 1]` |
| `!ImportValue` | Đọc Export của stack khác | `!ImportValue demo-dev-VpcId` |
| `!Base64` | Mã hoá UserData | `Fn::Base64: !Sub \| ...` |
| Pseudo parameter | `AWS::Region`, `AWS::AccountId`, `AWS::StackName`, `AWS::StackId`, `AWS::Partition`, `AWS::NoValue` | `!Ref AWS::NoValue` để bỏ một property theo điều kiện |

> 💡 **Mẹo:** Muốn tham chiếu SSM parameter / Secrets Manager mà không lộ giá trị trong template, dùng **dynamic reference**: `'{{resolve:ssm:/demo/prd/web/LOG_LEVEL}}'`, `'{{resolve:secretsmanager:demo/prd/db:SecretString:password}}'`.

### Vòng đời stack

```mermaid
stateDiagram-v2
    [*] --> CREATE_IN_PROGRESS: create-stack
    CREATE_IN_PROGRESS --> CREATE_COMPLETE
    CREATE_IN_PROGRESS --> ROLLBACK_IN_PROGRESS: lỗi (mặc định rollback)
    ROLLBACK_IN_PROGRESS --> ROLLBACK_COMPLETE: chỉ còn cách xoá stack
    CREATE_COMPLETE --> UPDATE_IN_PROGRESS: execute change set
    UPDATE_IN_PROGRESS --> UPDATE_COMPLETE
    UPDATE_IN_PROGRESS --> UPDATE_ROLLBACK_IN_PROGRESS: lỗi
    UPDATE_ROLLBACK_IN_PROGRESS --> UPDATE_ROLLBACK_COMPLETE
    UPDATE_ROLLBACK_IN_PROGRESS --> UPDATE_ROLLBACK_FAILED: rollback cũng lỗi
    UPDATE_ROLLBACK_FAILED --> UPDATE_ROLLBACK_COMPLETE: continue-update-rollback<br/>(có thể skip resource)
    CREATE_COMPLETE --> DELETE_IN_PROGRESS: delete-stack
    UPDATE_COMPLETE --> DELETE_IN_PROGRESS
    DELETE_IN_PROGRESS --> DELETE_COMPLETE
    DELETE_IN_PROGRESS --> DELETE_FAILED: bucket còn object, ENI còn dùng…
```

| Trạng thái khó chịu | Nguyên nhân hay gặp | Cách xử lý |
|---|---|---|
| `ROLLBACK_COMPLETE` | Tạo lần đầu bị lỗi | Không update được, phải **xoá stack** rồi tạo lại. Dùng `--disable-rollback` hoặc `--on-failure DO_NOTHING` khi debug để giữ lại tài nguyên lỗi |
| `UPDATE_ROLLBACK_FAILED` | Rollback không trả được tài nguyên về trạng thái cũ (bị xoá tay, hết quota) | `aws cloudformation continue-update-rollback --resources-to-skip ...` |
| `DELETE_FAILED` | S3 bucket còn object, Security Group đang được ENI khác dùng | Dọn tay rồi xoá lại, hoặc `--retain-resources` |

### Cập nhật tài nguyên: update hay replace?

Mỗi property trong tài liệu CloudFormation ghi rõ **Update requires**:

| Loại | Ý nghĩa | Ví dụ |
|---|---|---|
| **No interruption** | Sửa tại chỗ | Đổi tag, đổi SG của ALB |
| **Some interruption** | Sửa tại chỗ nhưng tài nguyên bị gián đoạn | Đổi `InstanceType` của EC2 (stop → start) |
| **Replacement** | Tạo cái **mới**, chuyển tham chiếu, rồi **xoá cái cũ** | Đổi `AvailabilityZone` của EC2, đổi `DBInstanceIdentifier`, đổi tên bucket |

> ⚠️ **Cảnh báo:** Replacement trên RDS / DynamoDB / S3 = **mất dữ liệu** nếu không có `UpdateReplacePolicy: Snapshot/Retain`. Luôn tạo **change set** và đọc cột *Replacement* trước khi execute.

### Bảo vệ tài nguyên

| Cơ chế | Bảo vệ khỏi | Cách khai báo |
|---|---|---|
| `DeletionPolicy: Retain / Snapshot / Delete / RetainExceptOnCreate` | Xoá **stack** hoặc xoá resource khỏi template | Thuộc tính cấp resource |
| `UpdateReplacePolicy: Retain / Snapshot / Delete` | Resource bị **replace** khi update | Thuộc tính cấp resource |
| **Stack policy** | Update vô tình động vào resource quan trọng | JSON policy gắn với stack |
| **Termination protection** | Xoá cả stack | `aws cloudformation update-termination-protection --enable-termination-protection` |
| IAM: chỉ cho phép thao tác qua **service role** của CloudFormation | Người dùng sửa tay tài nguyên | `--role-arn` khi tạo stack, user không có quyền trực tiếp |

```yaml
  Database:
    Type: AWS::RDS::DBInstance
    DeletionPolicy: Snapshot          # xoá stack → chụp snapshot cuối
    UpdateReplacePolicy: Snapshot     # bị replace → snapshot bản cũ
    Properties:
      DBInstanceClass: db.t4g.micro
      Engine: mysql
      ManageMasterUserPassword: true
      # ...
```

Stack policy chặn mọi update replace / delete lên database, cho phép phần còn lại:

```json
{
  "Statement": [
    { "Effect": "Allow", "Action": "Update:*", "Principal": "*", "Resource": "*" },
    {
      "Effect": "Deny",
      "Action": ["Update:Replace", "Update:Delete"],
      "Principal": "*",
      "Resource": "LogicalResourceId/Database"
    }
  ]
}
```

> 📝 **Thi:** `Snapshot` chỉ hỗ trợ một số loại resource có snapshot (RDS, EBS Volume, ElastiCache, Neptune, Redshift…). S3 bucket **không** có `Snapshot`. Mặc định của hầu hết resource là `Delete`; riêng `AWS::RDS::DBCluster` và `AWS::RDS::DBInstance` không khai báo `DBClusterIdentifier` thì mặc định `Snapshot`.

### Chia template: nested stack hay cross-stack export?

```mermaid
flowchart LR
    subgraph Nested["Nested stacks — 1 vòng đời"]
      P[Stack cha] --> N1[network.yaml]
      P --> N2[ecs.yaml]
      P --> N3[rds.yaml]
    end
    subgraph Cross["Cross-stack — vòng đời riêng"]
      NET[Stack network<br/>Export: VpcId] -->|ImportValue| APP1[Stack app A]
      NET -->|ImportValue| APP2[Stack app B]
    end
```

| | Nested stack (`AWS::CloudFormation::Stack`) | Cross-stack (Export / ImportValue) |
|---|---|---|
| Mục đích | **Tái sử dụng** template con (như module) | **Chia sẻ** tài nguyên giữa các stack do team khác nhau quản lý |
| Vòng đời | Cập nhật / xoá cùng stack cha | Độc lập |
| Ràng buộc | Template con phải nằm trên S3 (`aws cloudformation package` lo việc upload) | Không xoá / đổi được Export khi còn stack đang import |
| Dùng khi | Một ứng dụng chia nhiều file | Team platform giữ VPC, các team app dùng chung |

> 💡 **Mẹo:** Muốn chia sẻ giá trị mà **không bị khoá** như Export, ghi output vào **SSM Parameter Store** (`AWS::SSM::Parameter`) và stack khác đọc bằng parameter type `AWS::SSM::Parameter::Value<String>`.

### StackSets: một template, nhiều account / region

```mermaid
flowchart TB
    ADM[Management account<br/>hoặc delegated admin] -->|StackSet: guardrails.yaml| ORG{{AWS Organizations}}
    ORG --> OU1[OU Workloads/Prod]
    ORG --> OU2[OU Workloads/Dev]
    OU1 --> A1[Account prd-1<br/>ap-northeast-1, us-east-1]
    OU1 --> A2[Account prd-2]
    OU2 --> A3[Account dev-1]
    NEW[Account mới vào OU] -. auto-deployment .-> OU2
```

| | **Self-managed permissions** | **Service-managed permissions** |
|---|---|---|
| Quyền | Tự tạo role `AWSCloudFormationStackSetAdministrationRole` (admin) và `AWSCloudFormationStackSetExecutionRole` (mỗi account đích) | CloudFormation dùng trusted access với Organizations, tự tạo role |
| Đích | Danh sách account ID | **OU** của Organizations |
| Tự deploy cho account mới | ❌ | ✅ **Automatic deployment** |
| Dùng khi | Không dùng Organizations | Hầu hết trường hợp có Organizations / Control Tower |

Tham số triển khai cần nhớ: **Maximum concurrent accounts**, **Failure tolerance**, **Region concurrency** (sequential / parallel), **Region order**.

Use case điển hình: bật **CloudTrail / AWS Config / GuardDuty**, tạo **IAM role cho đội vận hành**, tạo **SNS topic cảnh báo** đồng loạt trên mọi account. Xem thêm [Multi-account](../10-nang-cao/02-multi-account.md).

### Custom resource

Khi CloudFormation không có sẵn resource (gọi API bên thứ ba, tra AMI theo logic riêng, dọn S3 bucket trước khi xoá…), dùng **custom resource** gọi **Lambda** (hoặc SNS):

```mermaid
sequenceDiagram
    participant CFN as CloudFormation
    participant L as Lambda
    participant S3 as Pre-signed S3 URL
    CFN->>L: Event: RequestType=Create/Update/Delete,<br/>ResourceProperties, ResponseURL
    L->>L: Làm việc cần làm
    L->>S3: PUT {Status: SUCCESS/FAILED, PhysicalResourceId, Data}
    S3-->>CFN: CloudFormation đọc kết quả
    Note over CFN,L: Không gửi response → stack treo tới khi hết timeout<br/>(mặc định 1 giờ, cấu hình được bằng ServiceTimeout)
```

```yaml
  EmptyBucketOnDelete:
    Type: Custom::EmptyBucket
    Properties:
      ServiceToken: !GetAtt EmptyBucketFunction.Arn
      ServiceTimeout: 300
      BucketName: !Ref UploadsBucket
```

> ⚠️ **Cảnh báo:** Lambda phải **luôn** gửi response, kể cả khi lỗi và khi `RequestType=Delete`. Dùng thư viện `cfn-response` (inline ZipFile) hoặc **CDK Provider framework** để khỏi tự xử lý.

Ngoài custom resource còn có **resource type** đăng ký trong **CloudFormation Registry** (public extension của bên thứ ba như Datadog, MongoDB Atlas, hoặc private type tự viết) và **Hooks** (chạy kiểm tra trước khi tạo / sửa resource).

### cfn-init, cfn-signal, CreationPolicy, WaitCondition

Mặc định CloudFormation coi EC2 là `CREATE_COMPLETE` ngay khi instance **chạy**, dù app bên trong chưa cài xong. Bộ **helper scripts** (gói `aws-cfn-bootstrap`) giải quyết chuyện đó:

| Script | Việc làm |
|---|---|
| `cfn-init` | Đọc `Metadata: AWS::CloudFormation::Init` và cài **packages → groups → users → sources → files → commands → services** (đúng thứ tự này) |
| `cfn-signal` | Báo thành công / thất bại về **CreationPolicy** hoặc **WaitCondition** |
| `cfn-hup` | Daemon theo dõi thay đổi Metadata khi update stack, chạy lại `cfn-init` |
| `cfn-get-metadata` | Đọc Metadata để debug |

```mermaid
sequenceDiagram
    participant CFN as CloudFormation
    participant EC2
    CFN->>EC2: Tạo instance (UserData)
    Note over CFN: CreationPolicy: chờ 1 tín hiệu, tối đa PT10M
    EC2->>EC2: dnf install aws-cfn-bootstrap
    EC2->>CFN: cfn-init đọc Metadata
    EC2->>EC2: Cài nginx, ghi file, bật service
    EC2->>CFN: cfn-signal -e 0 (thành công)
    CFN->>CFN: WebInstance = CREATE_COMPLETE
    Note over CFN,EC2: Không có tín hiệu trong 10 phút / tín hiệu lỗi → rollback
```

Trích đoạn ([file đầy đủ](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cloudformation/vpc-ec2.yaml)):

```yaml
  WebInstance:
    Type: AWS::EC2::Instance
    CreationPolicy:
      ResourceSignal:
        Count: 1
        Timeout: PT10M
    Metadata:
      AWS::CloudFormation::Init:
        configSets:
          default: [install, configure]
        install:
          packages:
            yum:            # cfn-init chưa có key "dnf"; trên AL2023 yum là alias của dnf
              nginx: []
        configure:
          files:
            /usr/share/nginx/html/index.html:
              content: !Sub |
                <h1>${ProjectName} (${Env})</h1>
          services:
            systemd:
              nginx:
                enabled: true
                ensureRunning: true
    Properties:
      UserData:
        Fn::Base64: !Sub |
          #!/bin/bash
          dnf install -y aws-cfn-bootstrap
          /opt/aws/bin/cfn-init -v --stack ${AWS::StackName} --resource WebInstance --region ${AWS::Region} || FAILED=1
          /opt/aws/bin/cfn-signal -e ${!FAILED:-0} --stack ${AWS::StackName} --resource WebInstance --region ${AWS::Region}
```

| | **CreationPolicy** | **WaitCondition** + WaitConditionHandle |
|---|---|---|
| Gắn với | EC2 Instance, Auto Scaling Group, WaitCondition | Resource riêng, chờ ở bất kỳ điểm nào |
| Dùng khi | Chờ instance / ASG sẵn sàng (khuyến nghị) | Chờ tín hiệu từ **bên ngoài** (hệ thống on-prem, bước thủ công) |

Với Auto Scaling Group còn có **UpdatePolicy**: `AutoScalingRollingUpdate` (thay dần theo batch, `MinInstancesInService`, `WaitOnResourceSignals`), `AutoScalingReplacingUpdate` (tạo ASG mới, chuyển sang), `AutoScalingScheduledAction`.

> 📝 **Thi:** "Stack báo CREATE_COMPLETE nhưng web chưa chạy" → **CreationPolicy + cfn-signal**. "Update Metadata nhưng instance không đổi" → cần **cfn-hup**. "Rolling update ASG đợi instance mới khoẻ" → `UpdatePolicy: AutoScalingRollingUpdate` + `WaitOnResourceSignals: true`.

### Kiểm tra template: cfn-lint, Guard, Hooks

| Công cụ | Kiểm tra | Chạy ở đâu |
|---|---|---|
| `aws cloudformation validate-template` | Cú pháp cơ bản | CLI |
| **cfn-lint** | Property sai, giá trị không hợp lệ, best practice | Local, pre-commit, CI |
| **CloudFormation Guard** (`cfn-guard`) | **Policy as code**: "mọi bucket phải bật mã hoá", "không SG nào mở 0.0.0.0/0 cổng 22" | CI, hoặc **Guard Hook** trong tài khoản |
| **Hooks** | Chặn tạo resource vi phạm ngay khi deploy | Trong CloudFormation (proactive) |
| Checkov / Trivy | Quét bảo mật đa IaC | CI |

Ví dụ rule Guard:

```
let buckets = Resources.*[ Type == 'AWS::S3::Bucket' ]

rule s3_block_public when %buckets !empty {
  %buckets.Properties.PublicAccessBlockConfiguration.BlockPublicAcls == true
  %buckets.Properties.PublicAccessBlockConfiguration.RestrictPublicBuckets == true
}
```

```bash
pip install cfn-lint && cfn-lint examples/cloudformation/*.yaml
cfn-guard validate --data template.yaml --rules s3.guard
```

### Đưa tài nguyên có sẵn vào CloudFormation

| Cách | Khi nào |
|---|---|
| **Resource import** (change set loại `IMPORT`) | Đã có template, muốn stack "nhận nuôi" resource tạo tay. Resource phải có `DeletionPolicy` |
| **IaC generator** | Quét account, chọn resource, sinh template (và có thể xuất sang CDK) |
| `cdk migrate` | Sinh app CDK từ template / stack / resource có sẵn |

```bash
aws cloudformation create-change-set --stack-name demo-dev-network \
  --change-set-name import-bucket --change-set-type IMPORT \
  --resources-to-import '[{"ResourceType":"AWS::S3::Bucket","LogicalResourceId":"LegacyBucket","ResourceIdentifier":{"BucketName":"demo-legacy-bucket"}}]' \
  --template-body file://template-with-bucket.yaml
```

### CDK: viết hạ tầng bằng ngôn ngữ lập trình

**AWS CDK** sinh template CloudFormation từ code TypeScript / Python / Java / C# / Go. Cuối cùng vẫn là **CloudFormation stack**: rollback, drift, change set, StackSets đều dùng được.

```mermaid
flowchart LR
    CODE[TypeScript<br/>lib/web-stack.ts] -->|cdk synth| TPL[CloudFormation template<br/>cdk.out/*.template.json]
    CODE -->|Docker build / zip| ASSET[Assets:<br/>image, Lambda code]
    ASSET -->|cdk deploy| BOOT[(Bootstrap stack CDKToolkit:<br/>S3 bucket, ECR repo, IAM roles)]
    TPL -->|cdk deploy| CFN[CloudFormation stack]
    CFN --> RES[VPC, ALB, ECS…]
```

**Ba cấp construct:**

| Cấp | Là gì | Ví dụ |
|---|---|---|
| **L1** (`Cfn*`) | Ánh xạ 1:1 với resource CloudFormation, phải khai báo đủ mọi thứ | `new ec2.CfnVPC(this, 'Vpc', { cidrBlock: '10.0.0.0/16' })` |
| **L2** | Resource có giá trị mặc định tốt, method tiện lợi (`grantRead`, `connections.allowFrom`) | `new ec2.Vpc(this, 'Vpc', { maxAzs: 2 })` tạo cả subnet, route table, IGW, NAT |
| **L3 (patterns)** | Kiến trúc trọn gói nhiều resource | `ApplicationLoadBalancedFargateService` = ALB + listener + target group + task def + service + SG |

**Khái niệm khác:** *App* (gốc, chứa nhiều stack) → *Stack* (= 1 CloudFormation stack) → *Construct*. *Context* (`-c env=prd`) truyền tham số. *Aspects* duyệt cây construct để áp quy tắc (ví dụ bắt buộc tag, `cdk-nag` kiểm tra bảo mật).

## Sơ đồ

Luồng làm việc với CloudFormation trong công ty:

```mermaid
flowchart LR
    DEV[Sửa template<br/>trên branch] --> PR[Pull request]
    PR --> LINT[CI: cfn-lint + cfn-guard]
    LINT --> CS[create-change-set<br/>đăng nội dung lên PR]
    CS --> REV{Review:<br/>có Replacement?}
    REV -->|OK| EXE[execute-change-set<br/>bằng service role]
    REV -->|Có replace DB| STOP[Dừng, sửa template]
    EXE --> MON[Theo dõi events<br/>rollback nếu lỗi]
    MON --> DRIFT[Drift detection định kỳ<br/>AWS Config rule]
```

## Thực hành

### Lab 1 — Stack VPC + EC2 với cfn-init

**Console:**

1. **CloudFormation → Stacks → Create stack → With new resources (standard)**.
2. *Prepare template*: **Choose an existing template** → *Upload a template file* → chọn `examples/cloudformation/vpc-ec2.yaml` → **Next**.
3. *Stack name*: `demo-dev-network`. Parameters: `Env = dev`, giữ mặc định còn lại → **Next**.
4. *Stack failure options*: chọn **Roll back all stack resources** (mặc định). Khi debug có thể chọn **Preserve successfully provisioned resources**.
5. Tích **I acknowledge that AWS CloudFormation might create IAM resources** (vì template có IAM role) → **Submit**.
6. Tab **Events** xem tiến trình. `WebInstance` sẽ dừng ở `CREATE_IN_PROGRESS` vài phút để chờ `cfn-signal`.
7. Tab **Outputs** → mở `WebUrl`.

**CLI:**

```bash
cd examples/cloudformation
aws cloudformation validate-template --template-body file://vpc-ec2.yaml

aws cloudformation deploy \
  --stack-name demo-dev-network \
  --template-file vpc-ec2.yaml \
  --parameter-overrides Env=dev \
  --capabilities CAPABILITY_IAM \
  --tags Project=demo Env=dev

aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query 'Stacks[0].Outputs' --output table
```

> 💡 **Mẹo:** `aws cloudformation deploy` tự tạo change set rồi execute; thêm `--no-execute-changeset` để chỉ tạo change set và xem trước.

| Capability | Cần khi template có |
|---|---|
| `CAPABILITY_IAM` | IAM resource không đặt tên cố định |
| `CAPABILITY_NAMED_IAM` | IAM resource có `RoleName` / `PolicyName` cố định |
| `CAPABILITY_AUTO_EXPAND` | Macro / `Transform` (SAM) / nested stack có macro |

### Lab 2 — Change set và drift

**Thay đổi an toàn bằng change set:**

```bash
# Đổi kích thước ổ đĩa cho env dev: sửa Mappings EnvConfig.dev.RootVolumeGiB = 12, rồi:
aws cloudformation create-change-set --stack-name demo-dev-network \
  --change-set-name bigger-disk --template-body file://vpc-ec2.yaml \
  --parameters ParameterKey=Env,UsePreviousValue=true \
  --capabilities CAPABILITY_IAM

aws cloudformation describe-change-set --stack-name demo-dev-network \
  --change-set-name bigger-disk \
  --query 'Changes[].ResourceChange.[Action,LogicalResourceId,Replacement]' --output table

aws cloudformation execute-change-set --stack-name demo-dev-network --change-set-name bigger-disk
aws cloudformation wait stack-update-complete --stack-name demo-dev-network
```

Trên Console: **Stack → Change sets → Create change set → Replace current template** → xem bảng *Changes*, cột **Replacement** (`True` / `False` / `Conditional`) → **Execute change set**.

**Phát hiện drift:**

```bash
# Sửa tay: thêm rule SSH vào Security Group trên Console (giả lập người khác sửa)
SG=$(aws cloudformation describe-stack-resource --stack-name demo-dev-network \
  --logical-resource-id WebSecurityGroup --query StackResourceDetail.PhysicalResourceId --output text)
aws ec2 authorize-security-group-ingress --group-id $SG --protocol tcp --port 22 --cidr 0.0.0.0/0

DID=$(aws cloudformation detect-stack-drift --stack-name demo-dev-network --query StackDriftDetectionId --output text)
aws cloudformation describe-stack-drift-detection-status --stack-drift-detection-id $DID
aws cloudformation describe-stack-resource-drifts --stack-name demo-dev-network \
  --stack-resource-drift-status-filters MODIFIED \
  --query 'StackResourceDrifts[].[LogicalResourceId,PropertyDifferences[0].PropertyPath,PropertyDifferences[0].DifferenceType]'

# Sửa lại cho khớp template
aws ec2 revoke-security-group-ingress --group-id $SG --protocol tcp --port 22 --cidr 0.0.0.0/0
```

> 📝 **Thi:** Drift detection **chỉ phát hiện**, không tự sửa. Muốn giám sát liên tục → AWS Config managed rule **`cloudformation-stack-drift-detection-check`** + EventBridge / SSM Automation để cảnh báo hoặc tự sửa.

### Lab 3 — ECS Fargate bằng CloudFormation

Template [`ecs-fargate.yaml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cloudformation/ecs-fargate.yaml) dùng lại VPC từ Lab 1 thông qua output, chạy app mẫu đã push lên ECR (xem [ECR](../06-ecs/02-ecr.md)):

```bash
VPC=$(aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query "Stacks[0].Outputs[?OutputKey=='VpcId'].OutputValue" --output text)
SUBNETS=$(aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query "Stacks[0].Outputs[?OutputKey=='PublicSubnetIds'].OutputValue" --output text)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)

aws cloudformation deploy --stack-name demo-dev-ecs --template-file ecs-fargate.yaml \
  --capabilities CAPABILITY_IAM \
  --parameter-overrides VpcId=$VPC SubnetIds=$SUBNETS \
    ImageUri=$ACCOUNT.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1 DesiredCount=1
```

Phần đáng chú ý trong template:

```yaml
  Service:
    Type: AWS::ECS::Service
    DependsOn: HttpListener           # target group phải gắn vào listener trước khi service đăng ký task
    Properties:
      DeploymentConfiguration:
        DeploymentCircuitBreaker:
          Enable: true
          Rollback: true              # task mới không khoẻ → ECS tự quay về revision cũ
```

> ⚠️ **Cảnh báo:** Khi ECS deploy thất bại và circuit breaker không bật, CloudFormation chờ service ổn định tới **3 giờ** rồi mới rollback. Luôn bật circuit breaker cho service tạo bằng CloudFormation.

Đổi image = cập nhật stack với `ImageUri` mới. Trong CI, nhiều team dùng cách này thay cho `aws ecs update-service` để mọi thay đổi đều đi qua CloudFormation.

### Lab 4 — Cùng kiến trúc bằng CDK (TypeScript)

Code đầy đủ ở [`examples/cdk`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/cdk). Phần chính `lib/web-stack.ts`:

```typescript
export class WebStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props: WebStackProps) {
    super(scope, id, props);
    const isPrd = props.envName === 'prd';

    // L2: VPC 2 AZ, dev không NAT, prd có subnet private + 2 NAT
    const vpc = new ec2.Vpc(this, 'Vpc', {
      maxAzs: 2,
      natGateways: isPrd ? 2 : 0,
      subnetConfiguration: [
        { name: 'public', subnetType: ec2.SubnetType.PUBLIC, cidrMask: 24 },
        ...(isPrd ? [{ name: 'app', subnetType: ec2.SubnetType.PRIVATE_WITH_EGRESS, cidrMask: 24 }] : []),
      ],
    });

    const cluster = new ecs.Cluster(this, 'Cluster', { vpc, clusterName: `demo-${props.envName}-cluster` });

    // Không truyền imageUri → CDK tự build ../app bằng Docker và push lên ECR của bootstrap
    const image = props.imageUri
      ? ecs.ContainerImage.fromRegistry(props.imageUri)
      : ecs.ContainerImage.fromAsset(path.join(__dirname, '..', '..', 'app'));

    // L3: ALB + listener + target group + task definition + service + security group
    const web = new ecsPatterns.ApplicationLoadBalancedFargateService(this, 'Web', {
      cluster,
      serviceName: `demo-${props.envName}-web`,
      cpu: 256,
      memoryLimitMiB: 512,
      desiredCount: isPrd ? 2 : 1,
      minHealthyPercent: 100,
      assignPublicIp: !isPrd,
      taskSubnets: { subnetType: isPrd ? ec2.SubnetType.PRIVATE_WITH_EGRESS : ec2.SubnetType.PUBLIC },
      circuitBreaker: { rollback: true },
      enableExecuteCommand: true,
      taskImageOptions: { image, containerName: 'web', containerPort: 3000, environment: { APP_ENV: props.envName } },
    });

    web.targetGroup.configureHealthCheck({ path: '/health' });
    web.service.autoScaleTaskCount({ minCapacity: isPrd ? 2 : 1, maxCapacity: isPrd ? 6 : 2 })
      .scaleOnCpuUtilization('Cpu', { targetUtilizationPercent: 60 });
  }
}
```

Khoảng 60 dòng TypeScript sinh ra template **30 resource** (dev) / **42 resource** (prd), gồm cả IAM role, log group, auto scaling.

```bash
cd examples/cdk
npm install
npx cdk bootstrap aws://$(aws sts get-caller-identity --query Account --output text)/ap-northeast-1
npx cdk synth > /tmp/web.yaml     # xem template sinh ra
npx cdk diff                      # tương đương change set
npx cdk deploy                    # dev: build + push image + deploy
npx cdk deploy -c env=prd -c imageUri=<ECR_URI>:<tag>
```

| Lệnh CDK | Việc làm |
|---|---|
| `cdk init app --language typescript` | Tạo project mới |
| `cdk bootstrap` | Tạo stack `CDKToolkit` (S3 bucket asset, ECR repo, IAM roles) — **1 lần / account / region** |
| `cdk synth` | Sinh template vào `cdk.out/` |
| `cdk diff` | So sánh với stack đang chạy |
| `cdk deploy [--hotswap]` | Deploy (`--hotswap` cập nhật nhanh Lambda / ECS bỏ qua CloudFormation — **chỉ dùng cho dev**) |
| `cdk watch` | Tự deploy khi sửa code (dev) |
| `cdk destroy` | Xoá stack |
| `cdk import` / `cdk migrate` | Đưa resource / template có sẵn vào CDK |

> 💡 **Mẹo:** Thêm **`cdk-nag`** (Aspect kiểm tra theo bộ quy tắc AWS Solutions / NIST) và **unit test** bằng `aws-cdk-lib/assertions` (`Template.fromStack(stack).hasResourceProperties('AWS::ECS::Service', {...})`) để bắt lỗi trước khi deploy.

### CloudFormation vs CDK vs Terraform

| Tiêu chí | CloudFormation | CDK | Terraform |
|---|---|---|---|
| Ngôn ngữ | YAML / JSON | TypeScript, Python, Java, C#, Go | HCL |
| State | AWS giữ | AWS giữ (qua CloudFormation) | Tự quản lý (S3 backend…) |
| Đa cloud / SaaS | Chỉ AWS (+ Registry extension) | Chỉ AWS (CDKTF bị HashiCorp ngừng phát triển từ 12/2025, cập nhật: 12/2026) | AWS, GCP, Azure, Cloudflare, Datadog, GitHub… |
| Rollback khi lỗi | ✅ Tự động | ✅ | ❌ (dừng giữa chừng, apply lại) |
| Xem trước | Change set | `cdk diff` | `terraform plan` (chi tiết hơn) |
| Hỗ trợ dịch vụ mới | Thường có ngay ngày ra mắt hoặc sớm | Theo CloudFormation, L2 có thể chậm hơn | Provider cộng đồng, thường nhanh |
| Nhiều account / region | **StackSets** sẵn có | StackSets / CDK Pipelines | Tự viết (provider alias, pipeline) |
| Đường cong học | Thấp, nhưng template dài | Cần biết lập trình; abstraction có thể "giấu" chi tiết | Trung bình |
| Công ty chọn khi | AWS-only, landing zone, Service Catalog, Control Tower | Team developer mạnh, muốn tái sử dụng construct, test bằng code | Đa cloud, đã có Terraform, cần quản lý cả SaaS |

## Kiểm tra kết quả

```bash
aws cloudformation describe-stacks --stack-name demo-dev-network --query 'Stacks[0].StackStatus'
curl -s "$(aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query "Stacks[0].Outputs[?OutputKey=='WebUrl'].OutputValue" --output text)" | head -5

aws cloudformation list-exports --query "Exports[?starts_with(Name,'demo-dev')].[Name,Value]" --output table
aws cloudformation list-imports --export-name demo-dev-VpcId   # stack nào đang dùng export này

# Instance đã nhận tín hiệu? (log cfn-init trên máy)
aws ssm start-session --target <InstanceId>
sudo tail -50 /var/log/cfn-init.log
```

## Dọn dẹp tài nguyên

Xoá theo thứ tự ngược với phụ thuộc (stack import trước, stack export sau):

```bash
npx cdk destroy --force                 # nếu đã deploy CDK (trong examples/cdk)
aws cloudformation delete-stack --stack-name demo-dev-ecs
aws cloudformation wait stack-delete-complete --stack-name demo-dev-ecs
aws cloudformation delete-stack --stack-name demo-dev-network
aws cloudformation wait stack-delete-complete --stack-name demo-dev-network
```

> ⚠️ **Cảnh báo:** Stack `CDKToolkit` (bootstrap) giữ lại S3 bucket và ECR repo chứa asset. Nếu không dùng CDK nữa: làm rỗng bucket + repo rồi xoá stack `CDKToolkit`.

## Ghi nhớ cho kỳ thi

- **Change set** = xem trước, đặc biệt cột **Replacement**. **Drift detection** chỉ phát hiện; giám sát liên tục dùng **AWS Config rule**.
- Bảo vệ dữ liệu: **DeletionPolicy** (xoá stack / xoá khỏi template), **UpdateReplacePolicy** (bị replace), **stack policy** (chặn update), **termination protection** (chặn xoá stack).
- **ROLLBACK_COMPLETE** sau khi tạo lỗi → phải xoá stack. **UPDATE_ROLLBACK_FAILED** → `continue-update-rollback` (có thể skip resource).
- **Nested stack** = tái sử dụng template; **Export/ImportValue** = chia sẻ giữa stack độc lập, không xoá được export đang được import.
- **StackSets + service-managed permissions + automatic deployment** = tự rải guardrail lên account mới trong OU.
- **Custom resource (Lambda)** cho logic CloudFormation không có; Lambda luôn phải trả response về pre-signed URL.
- **cfn-init** (cài theo Metadata), **cfn-signal** + **CreationPolicy** (chờ app sẵn sàng), **cfn-hup** (áp Metadata khi update), **WaitCondition** (tín hiệu từ bên ngoài).
- ASG: **UpdatePolicy** `AutoScalingRollingUpdate` / `AutoScalingReplacingUpdate`.
- Secret trong template: **dynamic reference** `{{resolve:secretsmanager:...}}`, tham số `NoEcho: true`. Không hard-code.
- Quyền: user chỉ có quyền CloudFormation + `iam:PassRole` cho **service role**, service role mới có quyền tạo tài nguyên.
- **SAM** = `Transform: AWS::Serverless-2016-10-31`, cần `CAPABILITY_AUTO_EXPAND`.
- **CDK** sinh CloudFormation; cần **bootstrap** mỗi account/region; L1/L2/L3 construct.

## Câu hỏi ôn tập

**1.** Một kỹ sư update stack và RDS instance bị thay thế, toàn bộ dữ liệu mất. Cần làm gì để lần sau CloudFormation **giữ lại bản sao dữ liệu** khi xảy ra replacement?

<details><summary>Đáp án</summary>

Thêm **`UpdateReplacePolicy: Snapshot`** (và `DeletionPolicy: Snapshot`) cho resource RDS. Đồng thời luôn tạo **change set** và kiểm tra cột *Replacement* trước khi execute; có thể thêm **stack policy** deny `Update:Replace` cho database.
</details>

**2.** Stack tạo EC2 báo `CREATE_COMPLETE` trong khi script cài ứng dụng còn chạy 8 phút nữa, khiến bước kiểm thử tự động phía sau thất bại. Giải pháp?

<details><summary>Đáp án</summary>

Thêm **CreationPolicy** (ResourceSignal, Count 1, Timeout PT15M) cho instance và gọi **`cfn-signal`** ở cuối UserData sau khi `cfn-init` cài xong. Stack chỉ hoàn thành khi nhận tín hiệu thành công, quá hạn thì rollback.
</details>

**3.** Công ty có 60 account trong AWS Organizations. Bộ phận bảo mật muốn mọi account (kể cả account tạo sau này) đều có một IAM role audit và AWS Config bật ở 2 region. Cách ít vận hành nhất?

<details><summary>Đáp án</summary>

**CloudFormation StackSets** với **service-managed permissions**, đích là OU (hoặc root), bật **automatic deployment**, chọn 2 region. Account mới vào OU sẽ tự nhận stack.
</details>

**4.** Team platform quản lý VPC trong stack `network` và export `VpcId`. Họ muốn đổi tên export nhưng CloudFormation báo lỗi. Vì sao, và cách thiết kế nào tránh được vấn đề này?

<details><summary>Đáp án</summary>

Không thể sửa / xoá một **export đang được stack khác `ImportValue`**. Phải cập nhật các stack đang import trước. Để giảm ràng buộc, có thể ghi giá trị vào **SSM Parameter Store** và stack khác đọc qua parameter type `AWS::SSM::Parameter::Value<String>` (hoặc dynamic reference).
</details>

**5.** Sau khi update stack, trạng thái là `UPDATE_ROLLBACK_FAILED` vì một Security Group đã bị xoá tay. Làm sao đưa stack về trạng thái dùng được?

<details><summary>Đáp án</summary>

Chạy **`continue-update-rollback`**, dùng `--resources-to-skip` để bỏ qua resource không thể khôi phục. Stack về `UPDATE_ROLLBACK_COMPLETE`, sau đó sửa template / tài nguyên cho khớp rồi update lại.
</details>

**6.** Cần xoá stack có S3 bucket chứa log. Bucket còn object nên xoá thất bại. Muốn stack tự dọn bucket khi xoá mà không cần thao tác tay, làm thế nào?

<details><summary>Đáp án</summary>

Dùng **custom resource** gọi Lambda: khi `RequestType=Delete` thì xoá hết object (và version) trong bucket rồi trả SUCCESS. Với CDK có sẵn `autoDeleteObjects: true` (bên dưới chính là custom resource). Nếu muốn **giữ** log thì ngược lại: đặt `DeletionPolicy: Retain`.
</details>

**7.** Team muốn đảm bảo không template nào tạo S3 bucket thiếu Block Public Access, và kiểm tra cả lúc review PR lẫn lúc deploy trong account. Công cụ nào?

<details><summary>Đáp án</summary>

Viết rule **CloudFormation Guard**: chạy `cfn-guard validate` trong CI khi review PR, và bật **Guard Hook** (CloudFormation Hooks) trong account để chặn ngay lúc deploy. Có thể bổ sung AWS Config rule để phát hiện bucket tạo ngoài CloudFormation.
</details>

**8.** Khi nào nên chọn CDK thay vì viết YAML CloudFormation trực tiếp?

<details><summary>Đáp án</summary>

Khi team mạnh về lập trình, cần **vòng lặp / điều kiện / abstraction** phức tạp, muốn **tái sử dụng construct** giữa nhiều dự án và **unit test** hạ tầng. Kết quả vẫn là CloudFormation nên giữ được rollback, drift detection, StackSets. YAML trực tiếp phù hợp khi template đơn giản, cần người không lập trình đọc được, hoặc dùng cho Service Catalog / StackSets đơn giản.
</details>
