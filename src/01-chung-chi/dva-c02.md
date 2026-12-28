# AWS Certified Developer – Associate (DVA-C03)

> **Mục tiêu:** ôn đúng trọng tâm cho developer: SDK/API, Lambda, DynamoDB, API Gateway, CI/CD, bảo mật ứng dụng, debug và tối ưu.
> **Cấp độ:** Associate · **Lệ phí:** 150 USD · **Thời gian:** 130 phút (+30 ESL) · **65 câu** · **Điểm đỗ:** 720/1000
> **Trang chính thức:** [Developer – Associate](https://aws.amazon.com/certification/certified-developer-associate/) (cập nhật: 12/2026)

> 📝 **Phiên bản đề:** DVA-C02 nhận thí sinh tới **30/11/2026**; từ **01/12/2026** là **DVA-C03**. Tên file chương này giữ `dva-c02.md` để link cũ không gãy, nội dung đã cập nhật cho DVA-C03. Phần lớn kiến thức C02 vẫn đúng; C03 bổ sung nội dung về **AI-assisted development** và tích hợp dịch vụ AI managed.

## 1. Ai nên thi?

- Backend/fullstack developer viết ứng dụng chạy trên AWS, đặc biệt **serverless** (Lambda, API Gateway, DynamoDB).
- Người muốn làm DevOps: DVA + SOA là bước đệm tốt cho DOP-C02.
- So với SAA: DVA hỏi sâu **cách code/cấu hình** (API call, SDK, header, retry, IAM cho app), SAA hỏi **chọn kiến trúc**.

## 2. Cấu trúc đề

| Domain | DVA-C03 | (DVA-C02 cũ) |
|---|---|---|
| 1. Development with AWS Services | **30%** | 32% |
| 2. Security | **26%** | 26% |
| 3. Testing and Deployment | **22%** | 24% (Deployment) |
| 4. Troubleshooting and Optimization | **22%** | 18% |

Dịch vụ mới vào phạm vi DVA-C03 (theo thông báo của AWS 09/2026): **Amazon Bedrock, Amazon Bedrock AgentCore, Amazon Q Developer, Kiro, Amazon Data Firehose, AWS PrivateLink**. Kiểm tra danh sách đầy đủ "in-scope services" trong exam guide trước khi thi.

> ⚠️ Số liệu tỉ trọng DVA-C03 trên đây tổng hợp từ nhiều nguồn luyện thi, khớp nhau nhưng chưa đối chiếu được với PDF chính thức — hãy kiểm tra lại exam guide.

## 3. Kiến thức cần ôn theo domain

### Domain 1 — Development with AWS Services (30%)

**AWS Lambda** — chủ đề lớn nhất:

| Khái niệm | Cần nhớ |
|---|---|
| Giới hạn | Timeout tối đa **15 phút**, memory 128 MB – 10 GB (CPU tăng theo memory), `/tmp` tối đa 10 GB, payload sync 6 MB |
| Kiểu gọi | **Synchronous** (API Gateway, SDK `RequestResponse`) · **Asynchronous** (S3, SNS, EventBridge — retry 2 lần, có DLQ/Destinations) · **Event source mapping** (SQS, Kinesis, DynamoDB Streams — Lambda poll) |
| Concurrency | Reserved concurrency (giới hạn & đảm bảo), Provisioned concurrency (chống cold start), throttle → lỗi 429 |
| Deploy | Version (bất biến), **Alias** (trỏ tới version, hỗ trợ weighted traffic shifting), Layers (chia sẻ thư viện), container image tới 10 GB |
| Cấu hình | Biến môi trường (mã hoá KMS), execution role, VPC (ENI — cần NAT/endpoint để ra ngoài), SnapStart (Java/Python/.NET) |
| Best practice | Khởi tạo SDK client **ngoài handler** để tái sử dụng kết nối; idempotent khi xử lý event có retry |

**Amazon DynamoDB:**

| Khái niệm | Cần nhớ |
|---|---|
| Khoá | Partition key (+ sort key). Chọn PK có **cardinality cao** để tránh hot partition |
| Index | **LSI** (cùng PK, khác SK, phải tạo cùng lúc tạo bảng) · **GSI** (PK/SK bất kỳ, tạo lúc nào cũng được, có capacity riêng) |
| Đọc | `GetItem`, `Query` (theo PK — hiệu quả), `Scan` (đọc cả bảng — tránh). Eventually vs **strongly consistent** (tốn gấp đôi RCU) |
| Capacity | On-demand vs Provisioned. **1 RCU** = 1 strongly consistent read/s ≤ 4 KB (hoặc 2 eventually). **1 WCU** = 1 write/s ≤ 1 KB |
| Ghi có điều kiện | `ConditionExpression` (optimistic locking với version attribute), `TransactWriteItems` |
| Khác | TTL (tự xoá item), **DynamoDB Streams** (trigger Lambda), DAX (cache), `ProjectionExpression`, pagination `LastEvaluatedKey` |

> 📝 Bài tính RCU kinh điển: đọc 10 item/s, mỗi item 6 KB, strongly consistent → mỗi item cần ⌈6/4⌉ = 2 RCU → **20 RCU**. Eventually consistent → 10 RCU.

**API Gateway:** REST API vs HTTP API (rẻ, nhanh, ít tính năng hơn) vs WebSocket API; stage & stage variables; Lambda proxy integration; usage plan + API key; throttling (429); caching (REST); CORS; mapping template; authorizer (IAM, Cognito, Lambda authorizer).

**Dịch vụ khác:** SQS (visibility timeout, long polling `WaitTimeSeconds`, DLQ, FIFO `MessageGroupId`/`MessageDeduplicationId`), SNS (message filtering), EventBridge, Step Functions (Standard vs Express), Kinesis (shard, partition key), S3 (pre-signed URL, multipart upload, event notification), ElastiCache (lazy loading vs write-through, TTL), **Amazon Bedrock** (gọi foundation model qua `InvokeModel`/`Converse` API, Knowledge Bases cho RAG, Guardrails).

**SDK & CLI:** credential provider chain (biến môi trường → file `~/.aws/credentials` → IAM role của EC2/ECS/Lambda), **exponential backoff + jitter** khi gặp `ThrottlingException`/5xx, pagination, `--dry-run`, waiters.

### Domain 2 — Security (26%)

| Chủ đề | Điểm then chốt |
|---|---|
| IAM cho app | Execution role cho Lambda, **task role** cho ECS (khác *task execution role*), instance profile cho EC2 |
| Cognito | **User Pool**: đăng ký/đăng nhập, trả JWT (ID/access/refresh token), hosted UI, social login. **Identity Pool**: đổi token lấy AWS credentials tạm thời |
| API auth | IAM (SigV4), Cognito authorizer, Lambda authorizer (token/request) |
| Mã hoá | KMS: **envelope encryption** (data key mã hoá dữ liệu, KMS key mã hoá data key), `GenerateDataKey`, giới hạn `Encrypt` API 4 KB. SSE-S3 / SSE-KMS / SSE-C, client-side encryption |
| Secrets | Secrets Manager (rotation qua Lambda) vs Parameter Store (SecureString, hierarchy `/app/prod/db`) |
| S3 | Bucket policy, pre-signed URL (quyền = quyền của người ký), CORS, Block Public Access |
| ACM | Chứng chỉ cho ALB/CloudFront/API Gateway |

### Domain 3 — Testing and Deployment (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| CI/CD | CodePipeline (stage/action), **CodeBuild** (`buildspec.yml`: phases install/pre_build/build/post_build, artifacts, cache, env từ Parameter Store/Secrets Manager), **CodeDeploy** (`appspec.yml`, hooks) |
| CodeDeploy | EC2/on-prem: in-place hoặc blue/green, hooks `BeforeInstall`, `AfterInstall`, `ApplicationStart`, `ValidateService`. Lambda/ECS: **Canary** (10% → 100%), **Linear** (10% mỗi N phút), **AllAtOnce** |
| SAM | `template.yaml` với `Transform: AWS::Serverless-2016-10-31`, `sam build`, `sam local invoke`, `sam deploy --guided`, `DeploymentPreference` (canary tích hợp CodeDeploy) |
| CloudFormation / CDK | Stack, change set, `Outputs`/`Export`, intrinsic function (`!Ref`, `!GetAtt`, `!Sub`), helper scripts; CDK synth ra CloudFormation |
| Elastic Beanstalk | Deployment policy: All at once, Rolling, Rolling with additional batch, **Immutable**, **Traffic splitting**, Blue/Green (swap CNAME); `.ebextensions` |
| Container | ECR, ECS task definition, rolling update / blue-green |
| Test | Lambda test event, `sam local`, API Gateway stage cho test, mock integration; AI-assisted: Amazon Q Developer/Kiro sinh test, review code |

### Domain 4 — Troubleshooting and Optimization (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| CloudWatch Logs | Log group/stream, **Logs Insights** query, metric filter → alarm, subscription filter |
| CloudWatch Metrics | Custom metric (`PutMetricData`), **Embedded Metric Format (EMF)**, high-resolution (1s), alarm |
| X-Ray | Trace, segment, **subsegment**, annotation (được index, dùng để filter) vs metadata (không index), sampling rule, service map; X-Ray daemon / ADOT. **CloudWatch Application Signals** |
| Lỗi hay gặp | 403 (IAM/policy), 429/`ThrottlingException` (backoff), 502 API Gateway (Lambda trả sai format proxy), 504 (timeout 29s mặc định của API Gateway REST integration), Lambda timeout, `ProvisionedThroughputExceededException` (DynamoDB hot partition) |
| Tối ưu | Lambda memory tuning (Lambda Power Tuning), caching (API Gateway, ElastiCache, DAX, CloudFront), S3 byte-range fetch, batch operation, giảm package size |

## 4. Các cặp dễ nhầm

| A | B | Phân biệt |
|---|---|---|
| ECS task role | Task execution role | Task role: quyền **app** gọi AWS (S3, DynamoDB). Execution role: quyền **ECS agent** pull image ECR, ghi log, lấy secret |
| LSI | GSI | LSI cùng PK, tạo lúc tạo bảng, dùng chung capacity. GSI tạo bất kỳ lúc nào, capacity riêng, chỉ eventually consistent |
| Query | Scan | Query theo PK, hiệu quả. Scan đọc toàn bảng |
| Annotation | Metadata (X-Ray) | Annotation được index để tìm kiếm |
| User Pool | Identity Pool | Authentication (ai) vs cấp AWS credentials (được làm gì) |
| Lazy loading | Write-through | Lazy: cache khi đọc miss, dữ liệu có thể cũ. Write-through: ghi DB đồng thời ghi cache, dữ liệu luôn mới nhưng cache phình |
| Reserved concurrency | Provisioned concurrency | Reserved: giới hạn/đảm bảo số concurrent. Provisioned: môi trường khởi tạo sẵn → không cold start (tốn tiền) |
| Immutable | Rolling (Beanstalk) | Immutable tạo ASG mới, rollback nhanh, an toàn nhất. Rolling giảm capacity trong lúc deploy |

## 5. Bẫy hay gặp

- ⚠️ Không bao giờ chọn đáp án **hard-code access key** trong code/biến môi trường → dùng IAM role.
- ⚠️ API Gateway REST integration timeout mặc định **29 giây** — Lambda chạy lâu hơn sẽ trả 504 dù Lambda chưa timeout.
- ⚠️ SQS visibility timeout phải **lớn hơn** thời gian xử lý message, nếu không message bị xử lý trùng.
- ⚠️ Lambda trong VPC private subnet **không có Internet** nếu không có NAT Gateway (hoặc VPC endpoint cho dịch vụ AWS).
- ⚠️ `Encrypt` của KMS chỉ nhận ≤ 4 KB → file lớn phải dùng envelope encryption (`GenerateDataKey`).

## 6. Lab trong sách nên làm

| Lab | Liên quan |
|---|---|
| [AWS CLI & SDK](../02-nen-tang/03-aws-cli.md) | Credential chain, profile |
| [DynamoDB & ElastiCache](../05-storage-database/05-dynamodb-elasticache.md) | Domain 1, 4 |
| [Serverless: Lambda, API Gateway, SQS/SNS/EventBridge](../10-nang-cao/03-serverless.md) | Domain 1 |
| [ECR](../06-ecs/02-ecr.md), [Lab: ECS Fargate](../06-ecs/04-lab-ecs-fargate.md) | Domain 3 |
| [GitHub Actions + OIDC](../08-cicd/01-github-actions-oidc.md), [Pipeline ECS](../08-cicd/02-pipeline-ecs.md), [Blue/Green](../08-cicd/04-blue-green.md) | Domain 3 |
| [Secrets Manager & Parameter Store](../09-van-hanh-bao-mat/02-secrets.md), [KMS](../09-van-hanh-bao-mat/03-kms.md) | Domain 2 |
| [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md) | Domain 4 |

## 7. Tài nguyên

- Exam guide DVA-C03 (link từ trang chứng chỉ ở trên) — đọc kỹ danh sách in-scope services
- Skill Builder: *Exam Prep Standard Course: DVA* + *Official Practice Question Set*
- Developer Guide của Lambda, DynamoDB, API Gateway (phần "Best practices")
- Khoá học: Stephane Maarek (Udemy). Đề luyện: Tutorials Dojo
- Tự tay làm: 1 API CRUD bằng SAM (API Gateway + Lambda + DynamoDB) + pipeline deploy canary

## 8. Câu hỏi mẫu

**Câu 1.** Lambda function đọc dữ liệu từ DynamoDB. Developer thấy mỗi lần gọi đều tạo kết nối mới, tốn thời gian. Cách cải thiện?
A. Tăng timeout · B. Khởi tạo DynamoDB client ngoài handler · C. Dùng provisioned concurrency · D. Chuyển sang Scan

**Câu 2.** Ứng dụng đọc 20 item/giây, mỗi item 9 KB, strongly consistent. Cần bao nhiêu RCU?
A. 20 · B. 40 · C. 60 · D. 45

**Câu 3.** ECS task cần ghi object vào S3. Quyền S3 nên gắn vào đâu?
A. Task execution role · B. Task role · C. Instance profile của EC2 host · D. Biến môi trường chứa access key

**Câu 4.** API dùng REST API Gateway + Lambda. Client thỉnh thoảng nhận lỗi 504, Lambda log cho thấy xử lý mất ~40 giây. Nguyên nhân?
A. Lambda hết memory · B. Vượt integration timeout của API Gateway · C. Throttle của Lambda · D. Thiếu CORS

**Câu 5.** Muốn deploy version mới của Lambda: 10% traffic trong 10 phút, nếu CloudWatch alarm bật thì tự rollback. Dùng gì?
A. Lambda alias + CodeDeploy `Canary10Percent10Minutes` · B. Tạo Lambda mới và đổi Route 53 · C. API Gateway stage variable · D. Lambda Layers

**Câu 6.** Mã hoá file 2 GB bằng KMS trước khi upload. Cách đúng?
A. Gọi `Encrypt` với cả file · B. Gọi `GenerateDataKey`, mã hoá file bằng plaintext data key, lưu encrypted data key cùng file · C. Chia file thành 4 KB rồi gọi `Encrypt` từng phần · D. Dùng `CreateKey` cho mỗi file

**Câu 7.** Muốn lọc trace X-Ray theo `customer_id`. Ghi `customer_id` vào đâu?
A. Metadata · B. Annotation · C. Segment name · D. Log group

**Câu 8.** Consumer SQS mất ~2 phút để xử lý một message nhưng message thường bị xử lý 2 lần. Sửa thế nào?
A. Bật long polling · B. Tăng visibility timeout lên > 2 phút · C. Chuyển sang SNS · D. Giảm retention period

**Câu 9.** Mobile app cho user đã đăng nhập upload ảnh trực tiếp lên S3 bằng credentials tạm thời. Dùng gì?
A. Cognito User Pool một mình · B. Cognito Identity Pool (kết hợp User Pool) · C. IAM user cho mỗi người dùng · D. Access key nhúng trong app

**Câu 10.** CodeDeploy (EC2, in-place): hook nào phù hợp để chạy script kiểm tra app đã hoạt động sau khi khởi động?
A. BeforeInstall · B. AfterInstall · C. ApplicationStart · D. ValidateService

<details>
<summary>Đáp án & giải thích</summary>

1. **B.** Code ngoài handler chạy 1 lần khi khởi tạo execution environment, được tái sử dụng giữa các lần gọi.
2. **C.** ⌈9/4⌉ = 3 RCU/item × 20 = 60.
3. **B.** Task role = quyền của ứng dụng. Execution role chỉ để pull image, ghi log, đọc secret khi khởi động.
4. **B.** REST API integration timeout mặc định 29 giây (có thể xin tăng cho Regional API, nhưng đáp án chuẩn là timeout API Gateway). Giải pháp: xử lý async (SQS/Step Functions) hoặc giảm thời gian.
5. **A.** Alias + CodeDeploy hỗ trợ canary/linear + rollback theo alarm (SAM `DeploymentPreference`).
6. **B.** Envelope encryption. `Encrypt` giới hạn 4 KB.
7. **B.** Annotation được index → dùng filter expression.
8. **B.** Visibility timeout ngắn hơn thời gian xử lý → message hiện lại cho consumer khác.
9. **B.** Identity Pool đổi token (từ User Pool) lấy credentials tạm thời với quyền giới hạn.
10. **D.** ValidateService là hook cuối để xác nhận deployment thành công.

</details>
