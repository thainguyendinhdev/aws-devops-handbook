#!/usr/bin/env node
import * as cdk from 'aws-cdk-lib';
import { WebStack } from '../lib/web-stack';

const app = new cdk.App();

// cdk deploy -c env=prd -c imageUri=123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:abc1234
const envName: string = app.node.tryGetContext('env') ?? 'dev';
const imageUri: string = app.node.tryGetContext('imageUri') ?? '';

new WebStack(app, `demo-${envName}-web`, {
  envName,
  imageUri,
  env: {
    account: process.env.CDK_DEFAULT_ACCOUNT,
    region: process.env.CDK_DEFAULT_REGION ?? 'ap-northeast-1',
  },
  tags: { Project: 'demo', Env: envName, ManagedBy: 'cdk' },
});
