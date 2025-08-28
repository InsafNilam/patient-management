#!/bin/bash

set -e # Stops the scripts if any command fails

echo "Deleting existing stack..."
aws --endpoint-url=http://localhost:4566 cloudformation delete-stack \
    --stack-name patient-management

# Wait for stack deletion to complete
echo "Waiting for stack deletion..."
aws --endpoint-url=http://localhost:4566 cloudformation wait stack-delete-complete \
    --stack-name patient-management || echo "Stack deletion completed or stack didn't exist"

echo "Deploying new stack..."
aws --endpoint-url=http://localhost:4566 cloudformation deploy \
    --stack-name patient-management \
    --template-file "./cdk.out/localstack.template.json"

# Give LocalStack some time to register resources
sleep 5

# List all available clusters first
echo "Available ECS clusters:"
aws --endpoint-url=http://localhost:4566 ecs list-clusters

# Get the actual cluster ARN
CLUSTER_ARN=$(aws --endpoint-url=http://localhost:4566 ecs list-clusters \
    --query "clusterArns[?contains(@, 'PatientManagement')]" \
    --output text)

if [ ! -z "$CLUSTER_ARN" ]; then
    echo "Found ECS Cluster ARN: $CLUSTER_ARN"

    # Extract cluster name from ARN
    CLUSTER_NAME=$(echo "$CLUSTER_ARN" | cut -d'/' -f2)
    echo "Cluster Name: $CLUSTER_NAME"

    # List services in the cluster
    echo "Listing services in cluster..."
    aws --endpoint-url=http://localhost:4566 ecs list-services --cluster "$CLUSTER_NAME"

    # Describe services for more details
    echo "Describing services..."
    SERVICES=$(aws --endpoint-url=http://localhost:4566 ecs list-services --cluster "$CLUSTER_NAME" --query "serviceArns" --output text)
    if [ ! -z "$SERVICES" ] && [ "$SERVICES" != "None" ]; then
        aws --endpoint-url=http://localhost:4566 ecs describe-services --cluster "$CLUSTER_NAME" --services $SERVICES \
            --query "services[*].[serviceName,taskDefinition,runningCount,pendingCount,desiredCount]" --output table
    else
        echo "No services found in cluster"
    fi

else
    echo "No PatientManagement ECS cluster found"
fi

echo "Checking for stack events/errors..."
aws --endpoint-url=http://localhost:4566 cloudformation describe-stack-events \
    --stack-name patient-management \
    --query "StackEvents[?ResourceStatus=='CREATE_FAILED' || ResourceStatus=='UPDATE_FAILED' || contains(ResourceStatus, 'ROLLBACK')].[Timestamp,ResourceType,LogicalResourceId,ResourceStatus,ResourceStatusReason]" \
    --output table

echo "Checking log groups..."
aws --endpoint-url=http://localhost:4566 logs describe-log-groups \
    --query "logGroups[*].logGroupName" --output table

echo "Checking databases..."
aws --endpoint-url=http://localhost:4566 rds describe-db-instances \
    --query "DBInstances[*].[DBInstanceIdentifier,DBInstanceStatus,Endpoint.Address,Endpoint.Port]" \
    --output table

echo "Checking MSK cluster details..."
aws --endpoint-url=http://localhost:4566 kafka list-clusters

MSK_ARN=$(aws --endpoint-url=http://localhost:4566 kafka list-clusters --query "ClusterInfoList[0].ClusterArn" --output text)

if [ "$MSK_ARN" != "None" ] && [ ! -z "$MSK_ARN" ]; then
    echo "MSK Cluster ARN: $MSK_ARN"

    aws --endpoint-url=http://localhost:4566 kafka get-bootstrap-brokers --cluster-arn "$MSK_ARN"
else
    echo "No MSK cluster found"
fi

echo "Checking load balancers..."
LB_DNS=$(aws --endpoint-url=http://localhost:4566 elbv2 describe-load-balancers \
    --query "LoadBalancers[0].DNSName" --output text 2>/dev/null || echo "No load balancer found")
echo "Load Balancer DNS: $LB_DNS"

echo "Stack deployment complete!"