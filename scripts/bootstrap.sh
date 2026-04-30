#!/usr/bin/env bash
##############################################################################
# bootstrap.sh - One-time setup for Everley Insurance Terraform state backend
#                and GitHub Actions OIDC IAM role
#
# Run ONCE before first terraform init:
#   bash scripts/bootstrap.sh
#
# Prerequisites:
#   - AWS CLI configured with admin credentials for account 803103365620
#   - Set GITHUB_ORG and GITHUB_REPO below
##############################################################################

set -euo pipefail

AWS_ACCOUNT_ID="803103365620"
AWS_REGION="us-east-1"
STATE_BUCKET="everley-terraform-state-${AWS_ACCOUNT_ID}"
LOCK_TABLE="everley-terraform-locks"
OIDC_ROLE_NAME="everley-github-actions-role"

# Update these to match your GitHub repository
GITHUB_ORG="your-github-org"
GITHUB_REPO="aws-everley-demo"

echo "================================================================"
echo " Everley Insurance - Terraform Bootstrap"
echo " Account : ${AWS_ACCOUNT_ID}"
echo " Region  : ${AWS_REGION}"
echo "================================================================"

# ---------------------------------------------------------------------------
# 1. S3 State Bucket
# ---------------------------------------------------------------------------
echo ""
echo "[1/4] Creating S3 state bucket: ${STATE_BUCKET}"

if aws s3api head-bucket --bucket "${STATE_BUCKET}" 2>/dev/null; then
  echo "      Bucket already exists — skipping."
else
  aws s3api create-bucket \
    --bucket "${STATE_BUCKET}" \
    --region "${AWS_REGION}"

  # Enable versioning (allows state recovery)
  aws s3api put-bucket-versioning \
    --bucket "${STATE_BUCKET}" \
    --versioning-configuration Status=Enabled

  # Enable server-side encryption
  aws s3api put-bucket-encryption \
    --bucket "${STATE_BUCKET}" \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "aws:kms"
        },
        "BucketKeyEnabled": true
      }]
    }'

  # Block all public access
  aws s3api put-public-access-block \
    --bucket "${STATE_BUCKET}" \
    --public-access-block-configuration \
      "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

  echo "      Created and secured."
fi

# ---------------------------------------------------------------------------
# 2. DynamoDB Lock Table
# ---------------------------------------------------------------------------
echo ""
echo "[2/4] Creating DynamoDB lock table: ${LOCK_TABLE}"

if aws dynamodb describe-table --table-name "${LOCK_TABLE}" --region "${AWS_REGION}" 2>/dev/null; then
  echo "      Table already exists — skipping."
else
  aws dynamodb create-table \
    --table-name "${LOCK_TABLE}" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region "${AWS_REGION}"

  echo "      Created."
fi

# ---------------------------------------------------------------------------
# 3. GitHub Actions OIDC Provider (only needed once per account)
# ---------------------------------------------------------------------------
echo ""
echo "[3/4] Setting up GitHub OIDC provider"

OIDC_PROVIDER_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "${OIDC_PROVIDER_ARN}" 2>/dev/null; then
  echo "      OIDC provider already exists — skipping."
else
  aws iam create-open-id-connect-provider \
    --url "https://token.actions.githubusercontent.com" \
    --client-id-list "sts.amazonaws.com" \
    --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1"

  echo "      Created."
fi

# ---------------------------------------------------------------------------
# 4. IAM Role for GitHub Actions
# ---------------------------------------------------------------------------
echo ""
echo "[4/4] Creating IAM role: ${OIDC_ROLE_NAME}"

TRUST_POLICY=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:${GITHUB_ORG}/${GITHUB_REPO}:*"
        }
      }
    }
  ]
}
EOF
)

if aws iam get-role --role-name "${OIDC_ROLE_NAME}" 2>/dev/null; then
  echo "      Role already exists — skipping."
else
  aws iam create-role \
    --role-name "${OIDC_ROLE_NAME}" \
    --assume-role-policy-document "${TRUST_POLICY}" \
    --description "GitHub Actions OIDC role for Everley Insurance Terraform"

  # Attach managed policies needed for the 3-tier infra
  for POLICY_ARN in \
    "arn:aws:iam::aws:policy/AmazonVPCFullAccess" \
    "arn:aws:iam::aws:policy/AmazonRDSFullAccess" \
    "arn:aws:iam::aws:policy/CloudWatchFullAccess" \
    "arn:aws:iam::aws:policy/IAMFullAccess" \
    "arn:aws:iam::aws:policy/AWSKeyManagementServicePowerUser"; do
    aws iam attach-role-policy \
      --role-name "${OIDC_ROLE_NAME}" \
      --policy-arn "${POLICY_ARN}"
  done

  # Allow role to read/write the state bucket and lock table
  aws iam put-role-policy \
    --role-name "${OIDC_ROLE_NAME}" \
    --policy-name "terraform-state-access" \
    --policy-document "{
      \"Version\": \"2012-10-17\",
      \"Statement\": [
        {
          \"Effect\": \"Allow\",
          \"Action\": [\"s3:GetObject\",\"s3:PutObject\",\"s3:DeleteObject\",\"s3:ListBucket\"],
          \"Resource\": [
            \"arn:aws:s3:::${STATE_BUCKET}\",
            \"arn:aws:s3:::${STATE_BUCKET}/*\"
          ]
        },
        {
          \"Effect\": \"Allow\",
          \"Action\": [\"dynamodb:GetItem\",\"dynamodb:PutItem\",\"dynamodb:DeleteItem\"],
          \"Resource\": \"arn:aws:dynamodb:${AWS_REGION}:${AWS_ACCOUNT_ID}:table/${LOCK_TABLE}\"
        }
      ]
    }"

  echo "      Created with required policies."
fi

echo ""
echo "================================================================"
echo " Bootstrap complete!"
echo ""
echo " OIDC Role ARN:"
echo "   arn:aws:iam::${AWS_ACCOUNT_ID}:role/${OIDC_ROLE_NAME}"
echo ""
echo " Next steps:"
echo "   1. Update GITHUB_ORG in this script if you haven't already"
echo "   2. Add DB_PASSWORD to GitHub Actions secrets"
echo "   3. cd terraform/environments/dev && terraform init"
echo "================================================================"
