"""
Lambda function: triggered by an S3 "object created" event on raw/*.csv.

1. Deletes old files under curated/ (CTAS requires an empty target location).
2. Starts the Step Functions state machine that rebuilds the curated Parquet table.

Environment variables:
  BUCKET              name of the data lake bucket (no s3:// prefix)
  STATE_MACHINE_ARN   ARN of the Step Functions state machine
"""
import os

import boto3

s3 = boto3.client("s3")
sfn = boto3.client("stepfunctions")


def lambda_handler(event, context):
    bucket = os.environ["BUCKET"]

    paginator = s3.get_paginator("list_objects_v2")
    for page in paginator.paginate(Bucket=bucket, Prefix="curated/"):
        keys = [{"Key": obj["Key"]} for obj in page.get("Contents", [])]
        if keys:
            s3.delete_objects(Bucket=bucket, Delete={"Objects": keys})

    sfn.start_execution(stateMachineArn=os.environ["STATE_MACHINE_ARN"])
    return "started"
