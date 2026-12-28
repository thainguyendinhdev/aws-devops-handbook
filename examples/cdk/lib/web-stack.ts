import * as path from 'node:path';
import * as cdk from 'aws-cdk-lib';
import { Construct } from 'constructs';
import * as ec2 from 'aws-cdk-lib/aws-ec2';
import * as ecs from 'aws-cdk-lib/aws-ecs';
import * as ecsPatterns from 'aws-cdk-lib/aws-ecs-patterns';
import * as logs from 'aws-cdk-lib/aws-logs';

export interface WebStackProps extends cdk.StackProps {
  envName: string;
  /** Image có sẵn trên ECR. Để trống -> CDK tự build examples/app và push lên ECR asset repo. */
  imageUri?: string;
}

export class WebStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props: WebStackProps) {
    super(scope, id, props);

    const isPrd = props.envName === 'prd';

    // L2 construct: 1 dòng = VPC 2 AZ, public + private subnet, route table, IGW
    const vpc = new ec2.Vpc(this, 'Vpc', {
      maxAzs: 2,
      // dev: không NAT (task chạy ở public subnet) để tiết kiệm; prd: 1 NAT / AZ
      natGateways: isPrd ? 2 : 0,
      subnetConfiguration: [
        { name: 'public', subnetType: ec2.SubnetType.PUBLIC, cidrMask: 24 },
        ...(isPrd
          ? [{ name: 'app', subnetType: ec2.SubnetType.PRIVATE_WITH_EGRESS, cidrMask: 24 }]
          : []),
      ],
    });

    const cluster = new ecs.Cluster(this, 'Cluster', {
      vpc,
      clusterName: `demo-${props.envName}-cluster`,
      containerInsightsV2: isPrd ? ecs.ContainerInsights.ENABLED : ecs.ContainerInsights.DISABLED,
    });

    const image = props.imageUri
      ? ecs.ContainerImage.fromRegistry(props.imageUri)
      : ecs.ContainerImage.fromAsset(path.join(__dirname, '..', '..', 'app'));

    // L3 construct (pattern): ALB + target group + listener + task definition + service + SG
    const web = new ecsPatterns.ApplicationLoadBalancedFargateService(this, 'Web', {
      cluster,
      serviceName: `demo-${props.envName}-web`,
      cpu: 256,
      memoryLimitMiB: 512,
      desiredCount: isPrd ? 2 : 1,
      minHealthyPercent: 100,
      maxHealthyPercent: 200,
      publicLoadBalancer: true,
      assignPublicIp: !isPrd,
      taskSubnets: { subnetType: isPrd ? ec2.SubnetType.PRIVATE_WITH_EGRESS : ec2.SubnetType.PUBLIC },
      circuitBreaker: { rollback: true },
      enableExecuteCommand: true,
      taskImageOptions: {
        image,
        containerName: 'web',
        containerPort: 3000,
        environment: { APP_ENV: props.envName },
        logDriver: ecs.LogDrivers.awsLogs({
          streamPrefix: 'web',
          logRetention: logs.RetentionDays.TWO_WEEKS,
        }),
      },
    });

    web.targetGroup.configureHealthCheck({ path: '/health', healthyThresholdCount: 2 });

    const scaling = web.service.autoScaleTaskCount({ minCapacity: isPrd ? 2 : 1, maxCapacity: isPrd ? 6 : 2 });
    scaling.scaleOnCpuUtilization('Cpu', { targetUtilizationPercent: 60 });

    new cdk.CfnOutput(this, 'AppUrl', { value: `http://${web.loadBalancer.loadBalancerDnsName}` });
  }
}
