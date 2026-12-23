#!/bin/bash
# ================================================================
#  elastic-ip.sh  -  TEST AN ELASTIC IP (A FIXED PUBLIC IP)
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (after launch.sh):
#       bash elastic-ip.sh
#
#  Normal public IP  -> CHANGES every time you stop/start a server
#  Elastic IP        -> STAYS THE SAME (you "own" it)
#
#  This script:
#    1. Gets an Elastic IP and attaches it to the server
#    2. Stops + starts the server to prove the IP stays the same
#    3. Detaches the Elastic IP and gives it back to AWS
#       (Elastic IPs are billed by the hour - don't keep it!)
# ================================================================

# Stop the script if any command fails
set -e

# Region (same as your other lab scripts)
export AWS_DEFAULT_REGION=eu-north-1


# ---------------------------------------------------------------
# 1) Find the server ID (if $IID is not already set)
# ---------------------------------------------------------------
if [ -z "$IID" ]; then
  IID=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=lab1-web-02" \
              "Name=instance-state-name,Values=running" \
    --query "Reservations[0].Instances[0].InstanceId" --output text)
fi
if [ "$IID" = "None" ] || [ -z "$IID" ]; then
  echo "ERROR: no running server named lab1-web-02. Run launch.sh first."
  exit 1
fi

# Show the server's CURRENT (normal) public IP for comparison
OLDIP=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text)
echo "Server: $IID   current public IP: $OLDIP"


# ---------------------------------------------------------------
# 2) Get (allocate) a new Elastic IP from AWS
# ---------------------------------------------------------------
# --tag-specifications  label Project=lab1 so you can find it
# --query AllocationId  the ID used to manage it (eipalloc-...)
ALLOC=$(aws ec2 allocate-address \
  --tag-specifications 'ResourceType=elastic-ip,Tags=[{Key=Project,Value=lab1}]' \
  --query AllocationId --output text)

# Look up the actual IP address of the new Elastic IP
EIP=$(aws ec2 describe-addresses --allocation-ids "$ALLOC" \
  --query "Addresses[0].PublicIp" --output text)
echo "New Elastic IP: $EIP   (allocation: $ALLOC)"


# ---------------------------------------------------------------
# 3) Attach (associate) the Elastic IP to the server
# ---------------------------------------------------------------
# The server's old normal IP is replaced by the Elastic IP.
aws ec2 associate-address --instance-id "$IID" --allocation-id "$ALLOC" \
  > /dev/null
echo "Elastic IP $EIP attached to $IID"


# ---------------------------------------------------------------
# 4) TEST: stop and start the server
# ---------------------------------------------------------------
# With an Elastic IP, the IP must stay the same after restart.
echo "Stopping the server (about 1 minute)..."
aws ec2 stop-instances --instance-ids "$IID" > /dev/null
aws ec2 wait instance-stopped --instance-ids "$IID"

echo "Starting the server..."
aws ec2 start-instances --instance-ids "$IID" > /dev/null
aws ec2 wait instance-running --instance-ids "$IID"

# Read the IP again after the restart
NEWIP=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text)
echo "IP after restart: $NEWIP"

if [ "$NEWIP" = "$EIP" ]; then
  echo "SUCCESS: same IP after restart - the Elastic IP works!"
else
  echo "Note: IP changed ($NEWIP vs $EIP) - check the Console."
fi

echo ""
echo "Check the website: http://$EIP"
read -p ">>> Press Enter to remove the Elastic IP (or Ctrl+C to keep it)..."


# ---------------------------------------------------------------
# 5) Detach (disassociate) the Elastic IP from the server
# ---------------------------------------------------------------
# First find the "association" = the link between IP and server
ASSOC=$(aws ec2 describe-addresses --allocation-ids "$ALLOC" \
  --query "Addresses[0].AssociationId" --output text)
aws ec2 disassociate-address --association-id "$ASSOC"
echo "Elastic IP detached from the server"


# ---------------------------------------------------------------
# 6) Release the Elastic IP (give it back to AWS)
# ---------------------------------------------------------------
# Don't keep it: public IPv4 addresses are billed by the hour.
aws ec2 release-address --allocation-id "$ALLOC"
echo "Elastic IP $EIP released"

echo ""
echo "The server gets a new normal public IP automatically."
echo "Find it with:"
echo "  aws ec2 describe-instances --instance-ids $IID --query \"Reservations[0].Instances[0].PublicIpAddress\" --output text"
