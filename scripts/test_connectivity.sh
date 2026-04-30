#!/usr/bin/env bash
##############################################################################
# test_connectivity.sh - Connectivity Verification for 3-Tier Architecture
# Everley Insurance - AWS Infrastructure Demo
#
# Usage:
#   bash scripts/test_connectivity.sh <vpc-id> [region]
#
# Pre-requisites:
#   - AWS CLI v2 configured with appropriate permissions
#   - jq installed
#   - Run AFTER terraform apply completes
##############################################################################

set -euo pipefail

VPC_ID="${1:?Usage: $0 <vpc-id> [region]}"
REGION="${2:-us-east-1}"

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0

log_pass() { echo -e "${GREEN}  [PASS]${NC} $1"; PASS_COUNT=$((PASS_COUNT + 1)); }
log_fail() { echo -e "${RED}  [FAIL]${NC} $1"; FAIL_COUNT=$((FAIL_COUNT + 1)); }
log_warn() { echo -e "${YELLOW}  [WARN]${NC} $1"; WARN_COUNT=$((WARN_COUNT + 1)); }
log_info() { echo -e "${BLUE}  [INFO]${NC} $1"; }
log_section() {
  echo ""
  echo -e "${BLUE}══════════════════════════════════════════════════${NC}"
  echo -e "${BLUE}  $1${NC}"
  echo -e "${BLUE}══════════════════════════════════════════════════${NC}"
}

##############################################################################
# SECTION 0: Print header
##############################################################################
echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  Everley Insurance - 3-Tier Connectivity Tests   ║${NC}"
echo -e "${BLUE}║  VPC: ${VPC_ID}                     ║${NC}"
echo -e "${BLUE}║  Region: ${REGION}                               ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════╝${NC}"

##############################################################################
# SECTION 1: VPC Verification
##############################################################################
log_section "1. VPC Verification"

VPC_STATE=$(aws ec2 describe-vpcs \
  --vpc-ids "$VPC_ID" \
  --region "$REGION" \
  --query 'Vpcs[0].State' \
  --output text 2>/dev/null || echo "NOT_FOUND")

if [ "$VPC_STATE" == "available" ]; then
  log_pass "VPC $VPC_ID is in 'available' state"
else
  log_fail "VPC $VPC_ID state: $VPC_STATE (expected: available)"
fi

VPC_CIDR=$(aws ec2 describe-vpcs \
  --vpc-ids "$VPC_ID" \
  --region "$REGION" \
  --query 'Vpcs[0].CidrBlock' \
  --output text)
log_info "VPC CIDR: $VPC_CIDR"

DNS_HOSTNAMES=$(aws ec2 describe-vpc-attribute \
  --vpc-id "$VPC_ID" \
  --attribute enableDnsHostnames \
  --region "$REGION" \
  --query 'EnableDnsHostnames.Value' \
  --output text)

if [ "$DNS_HOSTNAMES" == "True" ]; then
  log_pass "DNS hostnames enabled on VPC"
else
  log_warn "DNS hostnames NOT enabled on VPC (may affect RDS endpoint resolution)"
fi

##############################################################################
# SECTION 2: Internet Gateway
##############################################################################
log_section "2. Internet Gateway (IGW)"

IGW_ID=$(aws ec2 describe-internet-gateways \
  --filters "Name=attachment.vpc-id,Values=$VPC_ID" \
  --region "$REGION" \
  --query 'InternetGateways[0].InternetGatewayId' \
  --output text 2>/dev/null || echo "None")

if [ "$IGW_ID" != "None" ] && [ "$IGW_ID" != "null" ]; then
  log_pass "Internet Gateway found: $IGW_ID"

  IGW_STATE=$(aws ec2 describe-internet-gateways \
    --internet-gateway-ids "$IGW_ID" \
    --region "$REGION" \
    --query 'InternetGateways[0].Attachments[0].State' \
    --output text)

  if [ "$IGW_STATE" == "available" ]; then
    log_pass "IGW $IGW_ID is attached and available"
  else
    log_fail "IGW $IGW_ID attachment state: $IGW_STATE (expected: available)"
  fi
else
  log_fail "No Internet Gateway found attached to VPC $VPC_ID"
fi

##############################################################################
# SECTION 3: Subnet Tiers
##############################################################################
log_section "3. Subnet Tier Verification"

# Get all subnets in VPC
SUBNETS=$(aws ec2 describe-subnets \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --region "$REGION" \
  --query 'Subnets[*].{ID:SubnetId,CIDR:CidrBlock,AZ:AvailabilityZone,Public:MapPublicIpOnLaunch,Tags:Tags}' \
  --output json)

SUBNET_COUNT=$(echo "$SUBNETS" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")
log_info "Total subnets found: $SUBNET_COUNT"

if [ "$SUBNET_COUNT" -ge 6 ]; then
  log_pass "All 6 subnets exist (2 web + 2 app + 2 db)"
elif [ "$SUBNET_COUNT" -ge 3 ]; then
  log_warn "Only $SUBNET_COUNT subnets found (expected 6 for full HA)"
else
  log_fail "Only $SUBNET_COUNT subnets found (minimum 3 required)"
fi

# Check public vs private
PUBLIC_SUBNETS=$(aws ec2 describe-subnets \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=map-public-ip-on-launch,Values=true" \
  --region "$REGION" \
  --query 'Subnets[*].SubnetId' \
  --output text | wc -w | tr -d ' ')

PRIVATE_SUBNETS=$(aws ec2 describe-subnets \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=map-public-ip-on-launch,Values=false" \
  --region "$REGION" \
  --query 'Subnets[*].SubnetId' \
  --output text | wc -w | tr -d ' ')

log_info "Public subnets (Web tier): $PUBLIC_SUBNETS"
log_info "Private subnets (App+DB tiers): $PRIVATE_SUBNETS"

if [ "$PUBLIC_SUBNETS" -ge 2 ]; then
  log_pass "Web tier: $PUBLIC_SUBNETS public subnets found (HA ready)"
else
  log_warn "Web tier: only $PUBLIC_SUBNETS public subnet(s)"
fi

if [ "$PRIVATE_SUBNETS" -ge 4 ]; then
  log_pass "App+DB tiers: $PRIVATE_SUBNETS private subnets found"
else
  log_warn "App+DB tiers: only $PRIVATE_SUBNETS private subnet(s)"
fi

##############################################################################
# SECTION 4: NAT Gateway
##############################################################################
log_section "4. NAT Gateway Verification"

NAT_GATEWAYS=$(aws ec2 describe-nat-gateways \
  --filter "Name=vpc-id,Values=$VPC_ID" "Name=state,Values=available" \
  --region "$REGION" \
  --query 'NatGateways[*].{ID:NatGatewayId,State:State,SubnetId:SubnetId,PublicIP:NatGatewayAddresses[0].PublicIp}' \
  --output json)

NAT_COUNT=$(echo "$NAT_GATEWAYS" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")

if [ "$NAT_COUNT" -ge 2 ]; then
  log_pass "NAT Gateways: $NAT_COUNT available (one per AZ for HA)"
elif [ "$NAT_COUNT" -eq 1 ]; then
  log_warn "Only 1 NAT Gateway (single AZ — not HA; acceptable for demo)"
else
  log_fail "No available NAT Gateways found in VPC $VPC_ID"
fi

echo "$NAT_GATEWAYS" | python3 -c "
import json, sys
nats = json.load(sys.stdin)
for n in nats:
    print(f'  [INFO] NAT: {n[\"ID\"]} | Subnet: {n[\"SubnetId\"]} | Public IP: {n.get(\"PublicIP\",\"N/A\")}')
"

##############################################################################
# SECTION 5: Route Table Verification
##############################################################################
log_section "5. Route Table Verification"

# Public route table should have a route to IGW
PUBLIC_ROUTES=$(aws ec2 describe-route-tables \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=route.gateway-id,Values=$IGW_ID" \
  --region "$REGION" \
  --query 'RouteTables[*].RouteTableId' \
  --output text | wc -w | tr -d ' ')

if [ "$PUBLIC_ROUTES" -ge 1 ]; then
  log_pass "Public route table with IGW route found"
else
  log_fail "No public route table with IGW route found"
fi

# Private route tables should have NAT gateway routes
PRIVATE_ROUTES=$(aws ec2 describe-route-tables \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=route.nat-gateway-id,Values=*" \
  --region "$REGION" \
  --query 'RouteTables[*].RouteTableId' \
  --output text | wc -w | tr -d ' ')

if [ "$PRIVATE_ROUTES" -ge 1 ]; then
  log_pass "Private route table(s) with NAT Gateway route found: $PRIVATE_ROUTES"
else
  log_fail "No private route tables with NAT Gateway routes found"
fi

# DB tier route tables should have NO default route (internet isolated)
DB_ISOLATED=$(aws ec2 describe-route-tables \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=tag:Tier,Values=db" \
  --region "$REGION" \
  --query 'RouteTables[*].{ID:RouteTableId,Routes:Routes[?DestinationCidrBlock==`0.0.0.0/0`]}' \
  --output json 2>/dev/null || echo "[]")

HAS_DEFAULT=$(echo "$DB_ISOLATED" | python3 -c "
import json, sys
tables = json.load(sys.stdin)
for t in tables:
    if t.get('Routes'):
        print('HAS_DEFAULT')
        break
else:
    print('ISOLATED')
")

if [ "$HAS_DEFAULT" == "ISOLATED" ]; then
  log_pass "DB tier route table has NO default internet route (properly isolated)"
else
  log_warn "DB tier route table may have a default route — verify isolation"
fi

##############################################################################
# SECTION 6: Security Groups
##############################################################################
log_section "6. Security Group Verification"

# Check no SG allows unrestricted access on sensitive ports
SENSITIVE_SG=$(aws ec2 describe-security-groups \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=ip-permission.cidr,Values=0.0.0.0/0" \
    "Name=ip-permission.from-port,Values=22" \
  --region "$REGION" \
  --query 'SecurityGroups[*].GroupId' \
  --output text | wc -w | tr -d ' ')

if [ "$SENSITIVE_SG" -eq 0 ]; then
  log_pass "No security groups allow SSH (port 22) from 0.0.0.0/0"
else
  log_fail "$SENSITIVE_SG security group(s) allow SSH from 0.0.0.0/0 — SECURITY VIOLATION"
fi

MYSQL_OPEN=$(aws ec2 describe-security-groups \
  --filters \
    "Name=vpc-id,Values=$VPC_ID" \
    "Name=ip-permission.cidr,Values=0.0.0.0/0" \
    "Name=ip-permission.from-port,Values=3306" \
  --region "$REGION" \
  --query 'SecurityGroups[*].GroupId' \
  --output text | wc -w | tr -d ' ')

if [ "$MYSQL_OPEN" -eq 0 ]; then
  log_pass "No security groups allow MySQL (port 3306) from 0.0.0.0/0"
else
  log_fail "$MYSQL_OPEN security group(s) allow MySQL from 0.0.0.0/0 — SECURITY VIOLATION"
fi

##############################################################################
# SECTION 7: RDS Verification
##############################################################################
log_section "7. RDS Verification"

RDS_INSTANCES=$(aws rds describe-db-instances \
  --region "$REGION" \
  --query "DBInstances[?DBSubnetGroup.VpcId=='$VPC_ID'].{ID:DBInstanceIdentifier,Status:DBInstanceStatus,Encrypted:StorageEncrypted,Public:PubliclyAccessible,MultiAZ:MultiAZ,Backup:BackupRetentionPeriod,Endpoint:Endpoint.Address}" \
  --output json)

RDS_COUNT=$(echo "$RDS_INSTANCES" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")

if [ "$RDS_COUNT" -ge 1 ]; then
  log_pass "RDS instance(s) found in VPC: $RDS_COUNT"

  echo "$RDS_INSTANCES" | python3 -c "
import json, sys

instances = json.load(sys.stdin)
for rds in instances:
    id_ = rds['ID']
    status = rds['Status']
    encrypted = rds.get('Encrypted', False)
    public = rds.get('Public', True)
    multi_az = rds.get('MultiAZ', False)
    backup = rds.get('Backup', 0)
    endpoint = rds.get('Endpoint', 'N/A')

    print(f'')
    print(f'  RDS Instance: {id_}')
    print(f'    Status   : {status}')
    print(f'    Endpoint : {endpoint}')

    tag = lambda ok, v: f'\033[0;32m[PASS]\033[0m {v}' if ok else f'\033[0;31m[FAIL]\033[0m {v}'

    print(f'    {tag(encrypted, \"Storage encrypted: \" + str(encrypted))}')
    print(f'    {tag(not public, \"Publicly accessible: \" + str(public))}')
    print(f'    {tag(backup >= 7, \"Backup retention: \" + str(backup) + \" days\")}')
    print(f'    Multi-AZ : {multi_az}')
"
else
  log_warn "No RDS instances found in VPC $VPC_ID"
fi

##############################################################################
# SECTION 8: VPC Flow Logs
##############################################################################
log_section "8. VPC Flow Logs (Audit)"

FLOW_LOGS=$(aws ec2 describe-flow-logs \
  --filter "Name=resource-id,Values=$VPC_ID" \
  --region "$REGION" \
  --query 'FlowLogs[*].{ID:FlowLogId,Status:FlowLogStatus,Destination:LogDestination}' \
  --output json)

FLOW_COUNT=$(echo "$FLOW_LOGS" | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")

if [ "$FLOW_COUNT" -ge 1 ]; then
  log_pass "VPC Flow Logs enabled (EVERLEY-007 compliant)"
  echo "$FLOW_LOGS" | python3 -c "
import json, sys
logs = json.load(sys.stdin)
for l in logs:
    print(f'  [INFO] FlowLog: {l[\"ID\"]} | Status: {l[\"Status\"]} | Dest: {l[\"Destination\"]}')
"
else
  log_fail "VPC Flow Logs NOT enabled — violates EVERLEY-007 Audit Policy"
fi

##############################################################################
# FINAL SUMMARY
##############################################################################
echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║           CONNECTIVITY TEST SUMMARY             ║${NC}"
echo -e "${BLUE}╠══════════════════════════════════════════════════╣${NC}"
echo -e "${BLUE}║${NC}  ${GREEN}PASS: $PASS_COUNT${NC}  |  ${RED}FAIL: $FAIL_COUNT${NC}  |  ${YELLOW}WARN: $WARN_COUNT${NC}          ${BLUE}║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════╝${NC}"
echo ""

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo -e "${RED}  Result: FAILED - $FAIL_COUNT test(s) failed. Review findings above.${NC}"
  exit 1
else
  echo -e "${GREEN}  Result: ALL CHECKS PASSED${NC}"
  exit 0
fi
