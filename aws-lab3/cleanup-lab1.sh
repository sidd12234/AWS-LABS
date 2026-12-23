#!/bin/bash
# ================================================================
#  cleanup-lab1.sh  -  DELETE EVERYTHING FROM DEVOPS LAB 1
#  (Parts 1, 2 and 3 - in the order the PDF asks for)
# ----------------------------------------------------------------
#  Run on the control node:
#       bash cleanup-lab1.sh
#
#  Deletes, top-down (things depend on each other):
#    1. Auto Scaling group lab1-asg   (+ its servers)
#    2. Load balancer lab1-alb, then target group lab1-tg
#    3. Launch template lab1-web-lt
#    4. Elastic IPs on lab servers / tagged Project=lab1
#    5. Servers lab1-web-01, lab1-web-02 and any tagged Project=lab1
#    6. Golden AMIs (deregister)
#    7. Volumes: tagged Project=lab1 + restored from lab snapshots
#    8. Snapshots (lab backups + AMI snapshots)
#    9. Security groups lab1-web-sg, lab1-cli-sg, lab1-alb-sg
#   10. Key pair aws-lab1 in AWS        (asks first)
#   11. Local helper files
#  Then runs the PDF's "find anything left behind" checks.
#
#  WARNING: deleted things CANNOT be recovered.
#  It shows the list first and only continues if you type "yes".
# ================================================================

# Region (change if your lab uses another one)
export AWS_DEFAULT_REGION=eu-north-1

step() {
  echo ""
  echo "================================================"
  echo " $1"
  echo "================================================"
}
# Turn the AWS "None" answer into an empty value
clean() { [ "$1" = "None" ] && echo "" || echo "$1"; }


# ================================================================
# STEP 0 - FIND EVERYTHING AND ASK FOR CONFIRMATION
# ================================================================
step "STEP 0: Finding lab resources in $AWS_DEFAULT_REGION"

# Auto Scaling group(s): by name, or any using the lab template
ASGS=$(aws autoscaling describe-auto-scaling-groups \
  --query "AutoScalingGroups[?AutoScalingGroupName=='lab1-asg' || LaunchTemplate.LaunchTemplateName=='lab1-web-lt'].AutoScalingGroupName" \
  --output text)

# Load balancer and target group by name (empty if not found)
# (any name starting with "lab1-alb", e.g. lab1-alb-Internet-facing-IPv4)
ALB_ARN=$(clean "$(aws elbv2 describe-load-balancers \
  --query "LoadBalancers[?starts_with(LoadBalancerName,'lab1-alb')].LoadBalancerArn | [0]" \
  --output text 2>/dev/null)")
TG_ARN=$(clean "$(aws elbv2 describe-target-groups --names lab1-tg \
  --query "TargetGroups[0].TargetGroupArn" --output text 2>/dev/null)")

# Launch template
LT=$(clean "$(aws ec2 describe-launch-templates \
  --filters "Name=launch-template-name,Values=lab1-web-lt" \
  --query "LaunchTemplates[0].LaunchTemplateId" --output text)")

# Servers: tagged Project=lab1, OR named lab1-web-01 / lab1-web-02
# (lab1-web-01 was made in the console in Part 1, without the tag)
INSTANCES=$( (
  aws ec2 describe-instances \
    --filters "Name=tag:Project,Values=lab1" \
              "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query "Reservations[].Instances[].InstanceId" --output text
  aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=lab1-web-01,lab1-web-02" \
              "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query "Reservations[].Instances[].InstanceId" --output text
) | tr '\t ' '\n\n' | grep . | sort -u | tr '\n' ' ')

# Golden images (AMIs): tagged Project=lab1 or named lab1-golden-*
IMAGES=$( (
  aws ec2 describe-images --owners self \
    --filters "Name=tag:Project,Values=lab1" --query "Images[].ImageId" --output text
  aws ec2 describe-images --owners self \
    --filters "Name=name,Values=lab1-golden-*" --query "Images[].ImageId" --output text
) | tr '\t ' '\n\n' | grep . | sort -u | tr '\n' ' ')

# Snapshots: tagged Project=lab1 + the ones each AMI uses
SNAPSHOTS=$(aws ec2 describe-snapshots --owner-ids self \
  --filters "Name=tag:Project,Values=lab1" \
  --query "Snapshots[].SnapshotId" --output text)
for IMG in $IMAGES; do
  SNAPSHOTS="$SNAPSHOTS $(aws ec2 describe-images --image-ids "$IMG" \
    --query "Images[0].BlockDeviceMappings[].Ebs.SnapshotId" --output text)"
done
SNAPSHOTS=$(echo $SNAPSHOTS | tr ' ' '\n' | grep -v None | grep . | sort -u | tr '\n' ' ')

# Volumes: tagged Project=lab1 + any made FROM a lab snapshot
# (e.g. the restored disk, or data disks copied by Auto Scaling)
VOLUMES=$(aws ec2 describe-volumes --filters "Name=tag:Project,Values=lab1" \
  --query "Volumes[].VolumeId" --output text)
for S in $SNAPSHOTS; do
  VOLUMES="$VOLUMES $(aws ec2 describe-volumes --filters "Name=snapshot-id,Values=$S" \
    --query "Volumes[].VolumeId" --output text)"
done
VOLUMES=$(echo $VOLUMES | tr ' ' '\n' | grep . | sort -u | tr '\n' ' ')

# Elastic IPs tagged Project=lab1
EIPS=$(aws ec2 describe-addresses --filters "Name=tag:Project,Values=lab1" \
  --query "Addresses[].AllocationId" --output text)

# Security groups by name
SGS=$(aws ec2 describe-security-groups \
  --filters "Name=group-name,Values=lab1-web-sg,lab1-cli-sg,lab1-alb-sg" \
  --query "SecurityGroups[].[GroupId,GroupName]" --output text | tr '\t' ':' | tr '\n' ' ')

echo "Auto Scaling : ${ASGS:-none}"
echo "Load balancer: ${ALB_ARN:+lab1-alb}${ALB_ARN:-none}"
echo "Target group : ${TG_ARN:+lab1-tg}${TG_ARN:-none}"
echo "Launch tmpl  : ${LT:-none}"
echo "Servers      : ${INSTANCES:-none}"
echo "Images (AMI) : ${IMAGES:-none}"
echo "Volumes      : ${VOLUMES:-none}"
echo "Snapshots    : ${SNAPSHOTS:-none}"
echo "Elastic IPs  : ${EIPS:-none}"
echo "Sec. groups  : ${SGS:-none}"
echo ""
read -p "Delete ALL of the above? Type yes to continue: " ANSWER
if [ "$ANSWER" != "yes" ]; then
  echo "Cancelled. Nothing was deleted."
  exit 0
fi


# ================================================================
# STEP 1 - AUTO SCALING GROUP (must be first)
# ================================================================
step "STEP 1: Auto Scaling group"

# Otherwise Auto Scaling replaces every server we terminate.
# --force-delete also terminates the servers inside the group.
for G in $ASGS; do
  aws autoscaling delete-auto-scaling-group --auto-scaling-group-name "$G" --force-delete
  echo "Deleting $G (waiting until it is gone, 2-5 min)..."
  while [ -n "$(clean "$(aws autoscaling describe-auto-scaling-groups \
      --auto-scaling-group-names "$G" \
      --query "AutoScalingGroups[0].AutoScalingGroupName" --output text)")" ]; do
    sleep 15
  done
  echo "Deleted Auto Scaling group $G"
done
[ -z "$ASGS" ] && echo "None to delete."


# ================================================================
# STEP 2 - LOAD BALANCER, THEN TARGET GROUP
# ================================================================
step "STEP 2: Load balancer and target group"

# Load balancer first (the target group is in use until it's gone)
if [ -n "$ALB_ARN" ]; then
  aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN"
  aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB_ARN"
  echo "Deleted load balancer lab1-alb"
fi
if [ -n "$TG_ARN" ]; then
  aws elbv2 delete-target-group --target-group-arn "$TG_ARN" \
    && echo "Deleted target group lab1-tg"
fi
[ -z "$ALB_ARN$TG_ARN" ] && echo "None to delete."


# ================================================================
# STEP 3 - LAUNCH TEMPLATE
# ================================================================
step "STEP 3: Launch template"
if [ -n "$LT" ]; then
  aws ec2 delete-launch-template --launch-template-id "$LT" > /dev/null \
    && echo "Deleted launch template lab1-web-lt"
else
  echo "None to delete."
fi


# ================================================================
# STEP 4 - ELASTIC IPs (billed hourly)
# ================================================================
step "STEP 4: Elastic IPs"

# Elastic IPs attached to lab servers + any tagged Project=lab1
for ID in $INSTANCES; do
  EIPS="$EIPS $(aws ec2 describe-addresses --filters "Name=instance-id,Values=$ID" \
    --query "Addresses[].AllocationId" --output text)"
done
for ALLOC in $(echo $EIPS | tr ' ' '\n' | grep . | sort -u); do
  ASSOC=$(clean "$(aws ec2 describe-addresses --allocation-ids "$ALLOC" \
    --query "Addresses[0].AssociationId" --output text 2>/dev/null)")
  [ -n "$ASSOC" ] && aws ec2 disassociate-address --association-id "$ASSOC"
  aws ec2 release-address --allocation-id "$ALLOC" && echo "Released Elastic IP $ALLOC"
done
echo "Elastic IPs done."


# ================================================================
# STEP 5 - SERVERS (lab1-web-01, lab1-web-02, ...)
# ================================================================
step "STEP 5: Terminating servers"

if [ -n "$INSTANCES" ]; then
  # Terminate = delete for good. Root disks are deleted with them.
  aws ec2 terminate-instances --instance-ids $INSTANCES > /dev/null
  echo "Waiting for servers to terminate (1-2 min)..."
  aws ec2 wait instance-terminated --instance-ids $INSTANCES
  echo "Terminated: $INSTANCES"
else
  echo "None to delete."
fi


# ================================================================
# STEP 6 - GOLDEN AMIs (before their snapshots)
# ================================================================
step "STEP 6: Deregistering golden AMIs"
for IMG in $IMAGES; do
  aws ec2 deregister-image --image-id "$IMG" && echo "Deregistered $IMG"
done
[ -z "$IMAGES" ] && echo "None to delete."


# ================================================================
# STEP 7 - VOLUMES
# ================================================================
step "STEP 7: Deleting volumes"

# Extra disks are NOT deleted with their server. Disks that were
# root disks of terminated servers are already gone - skipped.
for V in $VOLUMES; do
  STATE=$(aws ec2 describe-volumes --volume-ids "$V" \
    --query "Volumes[0].State" --output text 2>/dev/null || echo gone)
  [ "$STATE" = "gone" ] || [ "$STATE" = "deleting" ] && continue
  if [ "$STATE" = "in-use" ]; then
    aws ec2 detach-volume --volume-id "$V" --force > /dev/null
    aws ec2 wait volume-available --volume-ids "$V"
  fi
  aws ec2 delete-volume --volume-id "$V" && echo "Deleted volume $V"
done
[ -z "$VOLUMES" ] && echo "None to delete."


# ================================================================
# STEP 8 - SNAPSHOTS
# ================================================================
step "STEP 8: Deleting snapshots"
for S in $SNAPSHOTS; do
  aws ec2 delete-snapshot --snapshot-id "$S" && echo "Deleted snapshot $S"
done
[ -z "$SNAPSHOTS" ] && echo "None to delete."


# ================================================================
# STEP 9 - SECURITY GROUPS
# ================================================================
step "STEP 9: Deleting security groups"

# lab1-cli-sg has a rule pointing at lab1-alb-sg, and the load
# balancer's network cards take a minute to disappear, so we
# try a few times (every 20 s, up to ~3 min).
for TRY in 1 2 3 4 5 6 7 8 9; do
  LEFT=""
  for PAIR in $SGS; do
    ID=${PAIR%%:*}; NAME=${PAIR#*:}
    if aws ec2 delete-security-group --group-id "$ID" 2>/dev/null; then
      echo "Deleted security group $NAME ($ID)"
    else
      LEFT="$LEFT $PAIR"
    fi
  done
  SGS=$LEFT
  [ -z "$SGS" ] && break
  echo "Still in use:$SGS - retrying in 20 s..."
  sleep 20
done
[ -n "$SGS" ] && echo "WARNING: could not delete:$SGS - delete it in the console later."


# ================================================================
# STEP 10 - KEY PAIR (OPTIONAL)
# ================================================================
step "STEP 10: Key pair"
# Removes the key from AWS only; ~/.ssh/aws-lab1 stays on this machine
read -p "Also delete key pair 'aws-lab1' from AWS? (yes/no): " KEYANS
if [ "$KEYANS" = "yes" ]; then
  aws ec2 delete-key-pair --key-name aws-lab1 && echo "Deleted key pair aws-lab1"
else
  echo "Key pair kept."
fi


# ================================================================
# STEP 11 - LOCAL HELPER FILES
# ================================================================
step "STEP 11: Local files"
rm -f webserver.sh page.sh lt-data.json && echo "Removed webserver.sh, page.sh, lt-data.json"


# ================================================================
# FINAL CHECK - the PDF's "find anything left behind" commands
# ================================================================
step "FINAL CHECK (all should be empty)"

echo "-- Resources tagged Project=lab1:"
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Project,Values=lab1 \
  --query "ResourceTagMappingList[].ResourceARN" --output text
echo "-- Running/stopped servers:"
aws ec2 describe-instances \
  --filters Name=instance-state-name,Values=running,stopped \
  --query "Reservations[].Instances[].InstanceId" --output text
echo "-- Unattached volumes:"
aws ec2 describe-volumes --filters Name=status,Values=available \
  --query "Volumes[].VolumeId" --output text
echo "-- Elastic IPs:"
aws ec2 describe-addresses --query "Addresses[].PublicIp" --output text
echo ""
echo "Empty = clean. (The tag list can lag a few minutes behind.)"
echo "Last step from the PDF: check Billing > Free Tier in the console."
