#!/bin/bash
# ================================================================
#  cleanup-lab1.sh  -  DELETE EVERYTHING CREATED BY lab1.sh
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer:
#       bash cleanup-lab1.sh
#
#  What it deletes (only things that belong to the lab):
#    1. Elastic IPs attached to lab servers
#    2. EC2 servers tagged  Project=lab1
#    3. EBS disks (volumes) tagged  Project=lab1
#    4. Snapshots tagged  Project=lab1
#    5. Security group  "lab1-cli-sg"
#    6. Key pair "aws-lab1" in AWS      (asks you first)
#    7. Local file webserver.sh
#
#  It does NOT touch anything without the Project=lab1 tag,
#  e.g. servers you created by hand in the AWS Console.
#
#  WARNING: deleted things CANNOT be recovered.
#  The script shows the list first and asks you to type "yes".
# ================================================================

# Make sure the region is right (change if your lab uses another)
export AWS_DEFAULT_REGION=eu-north-1

step() {
  echo ""
  echo "================================================"
  echo " $1"
  echo "================================================"
}


# ================================================================
# STEP 0 - FIND EVERYTHING AND ASK FOR CONFIRMATION
# ================================================================
step "STEP 0: Finding lab1 resources in $AWS_DEFAULT_REGION"

# Servers tagged Project=lab1 that are not already terminated
INSTANCES=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=lab1" \
            "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[].Instances[].InstanceId" --output text)

# Disks tagged Project=lab1
VOLUMES=$(aws ec2 describe-volumes \
  --filters "Name=tag:Project,Values=lab1" \
  --query "Volumes[].VolumeId" --output text)

# Snapshots tagged Project=lab1 (only your own, not public ones)
SNAPSHOTS=$(aws ec2 describe-snapshots --owner-ids self \
  --filters "Name=tag:Project,Values=lab1" \
  --query "Snapshots[].SnapshotId" --output text)

# Security group by name (empty if it doesn't exist)
SG=$(aws ec2 describe-security-groups \
  --filters "Name=group-name,Values=lab1-cli-sg" \
  --query "SecurityGroups[0].GroupId" --output text)
[ "$SG" = "None" ] && SG=""

echo "Servers   : ${INSTANCES:-none}"
echo "Volumes   : ${VOLUMES:-none}"
echo "Snapshots : ${SNAPSHOTS:-none}"
echo "Sec. group: ${SG:-none}"
echo ""
read -p "Delete ALL of the above? Type yes to continue: " ANSWER
if [ "$ANSWER" != "yes" ]; then
  echo "Cancelled. Nothing was deleted."
  exit 0
fi


# ================================================================
# STEP 1 - RELEASE ELASTIC IPs ON LAB SERVERS
# ================================================================
step "STEP 1: Releasing Elastic IPs"

# For each lab server, find any Elastic IP attached to it,
# detach it and give it back to AWS (Elastic IPs cost money)
for ID in $INSTANCES; do
  for ALLOC in $(aws ec2 describe-addresses \
      --filters "Name=instance-id,Values=$ID" \
      --query "Addresses[].AllocationId" --output text); do
    ASSOC=$(aws ec2 describe-addresses --allocation-ids "$ALLOC" \
      --query "Addresses[0].AssociationId" --output text)
    aws ec2 disassociate-address --association-id "$ASSOC"
    aws ec2 release-address --allocation-id "$ALLOC"
    echo "Released Elastic IP $ALLOC (was on $ID)"
  done
done
echo "Elastic IPs done."


# ================================================================
# STEP 2 - TERMINATE (DELETE) THE SERVERS
# ================================================================
step "STEP 2: Terminating servers"

if [ -n "$INSTANCES" ]; then
  # Terminate = delete the server permanently.
  # Its main (root) disk is deleted automatically too.
  aws ec2 terminate-instances --instance-ids $INSTANCES > /dev/null
  echo "Waiting for servers to terminate (1-2 minutes)..."
  aws ec2 wait instance-terminated --instance-ids $INSTANCES
  echo "Terminated: $INSTANCES"
else
  echo "No servers to delete."
fi


# ================================================================
# STEP 3 - DELETE THE EXTRA DISKS (VOLUMES)
# ================================================================
step "STEP 3: Deleting volumes"

# Extra disks are NOT deleted with the server - they become
# "available" (unplugged). Now we delete them.
for V in $VOLUMES; do
  # If still attached somewhere, force-detach first
  STATE=$(aws ec2 describe-volumes --volume-ids "$V" \
    --query "Volumes[0].State" --output text 2>/dev/null || echo gone)
  if [ "$STATE" = "in-use" ]; then
    aws ec2 detach-volume --volume-id "$V" --force > /dev/null
    aws ec2 wait volume-available --volume-ids "$V"
  fi
  if [ "$STATE" != "gone" ]; then
    aws ec2 delete-volume --volume-id "$V" && echo "Deleted volume $V"
  fi
done
[ -z "$VOLUMES" ] && echo "No volumes to delete."


# ================================================================
# STEP 4 - DELETE THE SNAPSHOTS (BACKUPS)
# ================================================================
step "STEP 4: Deleting snapshots"

for S in $SNAPSHOTS; do
  aws ec2 delete-snapshot --snapshot-id "$S" && echo "Deleted snapshot $S"
done
[ -z "$SNAPSHOTS" ] && echo "No snapshots to delete."


# ================================================================
# STEP 5 - DELETE THE SECURITY GROUP (FIREWALL)
# ================================================================
step "STEP 5: Deleting security group"

# Only works when NO server uses it any more.
# If another server (e.g. made in the Console) still uses it,
# this fails with "DependencyViolation" - that's OK, just a warning.
if [ -n "$SG" ]; then
  aws ec2 delete-security-group --group-id "$SG" \
    && echo "Deleted security group $SG" \
    || echo "WARNING: could not delete $SG - another server still uses it."
else
  echo "No security group to delete."
fi


# ================================================================
# STEP 6 - KEY PAIR (OPTIONAL)
# ================================================================
step "STEP 6: Key pair"

# Removes the key from AWS only. Your files in ~/.ssh stay,
# so you can upload the same key again later.
read -p "Also delete key pair 'aws-lab1' from AWS? (yes/no): " KEYANS
if [ "$KEYANS" = "yes" ]; then
  aws ec2 delete-key-pair --key-name aws-lab1 && echo "Deleted key pair aws-lab1"
else
  echo "Key pair kept."
fi


# ================================================================
# STEP 7 - LOCAL FILE
# ================================================================
step "STEP 7: Local files"

# Remove the user data script that lab1.sh created
rm -f webserver.sh && echo "Removed webserver.sh"


# ================================================================
# DONE - FINAL CHECK
# ================================================================
step "DONE - checking nothing is left"

echo "Servers left  :" $(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=lab1" \
            "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[].Instances[].InstanceId" --output text)
echo "Volumes left  :" $(aws ec2 describe-volumes \
  --filters "Name=tag:Project,Values=lab1" --query "Volumes[].VolumeId" --output text)
echo "Snapshots left:" $(aws ec2 describe-snapshots --owner-ids self \
  --filters "Name=tag:Project,Values=lab1" --query "Snapshots[].SnapshotId" --output text)
echo "Elastic IPs   :" $(aws ec2 describe-addresses --query "Addresses[].PublicIp" --output text)
echo ""
echo "Empty lines above = everything is cleaned up."
echo "If 'Elastic IPs' shows an address, release it in the Console"
echo "(EC2 -> Elastic IPs) if you don't need it - it is billed hourly."
