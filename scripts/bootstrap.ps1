##############################################################################
# bootstrap.ps1 - Creates S3 state bucket + DynamoDB lock table
# Everley Insurance - Account 803103365620
#
# Run from repo root:  .\scripts\bootstrap.ps1
##############################################################################

$ErrorActionPreference = "Stop"

# Refresh PATH so aws/terraform are available
$env:PATH = [System.Environment]::GetEnvironmentVariable("PATH","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("PATH","User")

$AWS_ACCOUNT_ID = "803103365620"
$AWS_REGION     = "us-east-1"
$STATE_BUCKET   = "everley-terraform-state-$AWS_ACCOUNT_ID"
$LOCK_TABLE     = "everley-terraform-locks"

Write-Host "================================================================" -ForegroundColor Cyan
Write-Host " Everley Insurance - Terraform Bootstrap"
Write-Host " Account : $AWS_ACCOUNT_ID"
Write-Host " Region  : $AWS_REGION"
Write-Host "================================================================" -ForegroundColor Cyan

Write-Host "`n[0/2] Verifying AWS credentials..." -ForegroundColor Yellow
aws sts get-caller-identity
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: AWS credentials not configured. Run: aws configure" -ForegroundColor Red
    exit 1
}

Write-Host "`n[1/2] Creating S3 state bucket: $STATE_BUCKET" -ForegroundColor Yellow
aws s3api head-bucket --bucket $STATE_BUCKET 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "      Already exists - skipping." -ForegroundColor Gray
} else {
    aws s3api create-bucket --bucket $STATE_BUCKET --region $AWS_REGION
    aws s3api put-bucket-versioning --bucket $STATE_BUCKET --versioning-configuration Status=Enabled
    aws s3api put-bucket-encryption --bucket $STATE_BUCKET --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"aws:kms"},"BucketKeyEnabled":true}]}'
    aws s3api put-public-access-block --bucket $STATE_BUCKET --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    Write-Host "      Created and secured." -ForegroundColor Green
}

Write-Host "`n[2/2] Creating DynamoDB lock table: $LOCK_TABLE" -ForegroundColor Yellow
aws dynamodb describe-table --table-name $LOCK_TABLE --region $AWS_REGION 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "      Already exists - skipping." -ForegroundColor Gray
} else {
    aws dynamodb create-table `
        --table-name $LOCK_TABLE `
        --attribute-definitions AttributeName=LockID,AttributeType=S `
        --key-schema AttributeName=LockID,KeyType=HASH `
        --billing-mode PAY_PER_REQUEST `
        --region $AWS_REGION
    Write-Host "      Created." -ForegroundColor Green
}

Write-Host "`n================================================================" -ForegroundColor Cyan
Write-Host " Bootstrap complete! Next steps:" -ForegroundColor Green
Write-Host "   1. Add DB_PASSWORD to GitHub Actions secrets"
Write-Host "   2. Push code to GitHub - pipeline triggers automatically"
Write-Host "================================================================" -ForegroundColor Cyan
