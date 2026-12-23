#!/bin/bash
# ================================================================
#  create-sg.sh  -  CREATE THE FIREWALL (SECURITY GROUP) FOR LAB 1
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer:
#       bash create-sg.sh
#
#  A security group is a FIREWALL for your EC2 server.
#  It decides who is allowed to connect, and on which port.
#  This script creates "lab1-cli-sg" and opens:
#    - port 22 (SSH login)    -> only from YOUR computer's IP
#    - port 80 (HTTP website) -> from anyone on the internet
#
#  Run this ONCE, before lab1.sh.
# ================================================================

# Stop the script if any command fails
set -e

# Region where the firewall is created (must match your servers)
export AWS_DEFAULT_REGION=eu-north-1


# ---------------------------------------------------------------
# 1) Find YOUR public IP address
# ---------------------------------------------------------------
# This AWS website simply replies with the IP you are coming from.
# -s = silent (no progress bar). tr removes the trailing newline.
MYIP=$(curl -s https://checkip.amazonaws.com | tr -d '[:space:]')
echo "Your public IP: $MYIP"


# ---------------------------------------------------------------
# 2) Find your DEFAULT VPC (your private network in AWS)
# ---------------------------------------------------------------
# Every AWS account has one default VPC per region.
# The firewall must be created inside a VPC.
VPC=$(aws ec2 describe-vpcs \
  --filters Name=is-default,Values=true \
  --query "Vpcs[0].VpcId" --output text)
echo "Default VPC: $VPC"


# ---------------------------------------------------------------
# 3) Create the security group, or reuse it if it already exists
# ---------------------------------------------------------------
# First check if "lab1-cli-sg" already exists (e.g. from an
# earlier try) - creating it twice gives a "Duplicate" error.
SG=$(aws ec2 describe-security-groups \
  --filters "Name=group-name,Values=lab1-cli-sg" "Name=vpc-id,Values=$VPC" \
  --query "SecurityGroups[0].GroupId" --output text)

if [ "$SG" = "None" ] || [ -z "$SG" ]; then
  # Create a new, empty firewall:
  #   --group-name   name you will see in the Console
  #   --description  short text explaining what it is for
  #   --vpc-id       network it belongs to (from step 2)
  #   --query        only print the new group ID (sg-...)
  SG=$(aws ec2 create-security-group \
    --group-name lab1-cli-sg \
    --description "Lab1 web via CLI" \
    --vpc-id "$VPC" \
    --query GroupId --output text)
  echo "Created security group: $SG"
else
  echo "Security group already exists, reusing: $SG"
fi


# ---------------------------------------------------------------
# 4) Allow SSH (port 22) ONLY from your IP
# ---------------------------------------------------------------
# --protocol tcp  type of connection
# --port 22       SSH = remote login to the server
# --cidr IP/32    /32 means "exactly this ONE IP address"
# "|| echo" = if the rule already exists, just show a note
aws ec2 authorize-security-group-ingress \
  --group-id "$SG" --protocol tcp --port 22 --cidr "$MYIP/32" \
  > /dev/null \
  && echo "Allowed SSH (22) from $MYIP" \
  || echo "SSH rule for $MYIP already exists - skipped"


# ---------------------------------------------------------------
# 5) Allow HTTP (port 80) from EVERYONE
# ---------------------------------------------------------------
# --port 80          HTTP = normal website traffic
# --cidr 0.0.0.0/0   means "any IP address on the internet"
aws ec2 authorize-security-group-ingress \
  --group-id "$SG" --protocol tcp --port 80 --cidr 0.0.0.0/0 \
  > /dev/null \
  && echo "Allowed HTTP (80) from anywhere" \
  || echo "HTTP rule already exists - skipped"


# ---------------------------------------------------------------
# 6) Show the result
# ---------------------------------------------------------------
echo ""
echo "SG=$SG"
echo ""
# List the rules as a table so you can check them
aws ec2 describe-security-groups --group-ids "$SG" \
  --query "SecurityGroups[0].IpPermissions[].[FromPort,IpProtocol,IpRanges[0].CidrIp]" \
  --output table
