#!/bin/bash
# ================================================================
#  add-disk.sh  -  CREATE A 1 GB DISK AND ATTACH IT TO THE SERVER
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (after launch.sh):
#       bash add-disk.sh
#
#  An EBS volume is an extra disk for your EC2 server -
#  like plugging in a USB drive.
# ================================================================

# Stop the script if any command fails
set -e

# Region (same as your other lab scripts)
export AWS_DEFAULT_REGION=eu-north-1


# ---------------------------------------------------------------
# 1) Find the server ID (if $IID is not already set)
# ---------------------------------------------------------------
# Looks for the RUNNING server named "lab1-web-02"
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
echo "Server: $IID"


# ---------------------------------------------------------------
# 2) Find which Availability Zone the server is in
# ---------------------------------------------------------------
# A disk can ONLY attach to a server in the SAME zone,
# so we create the disk in the server's zone.
AZ=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query "Reservations[0].Instances[0].Placement.AvailabilityZone" \
  --output text)
echo "Zone: $AZ"


# ---------------------------------------------------------------
# 3) Create the disk
# ---------------------------------------------------------------
#   --availability-zone   same zone as the server (step 2)
#   --size 1              1 GB
#   --volume-type gp3     standard SSD type
#   --tag-specifications  label Project=lab1 (cleanup finds it)
#   --query               only print the new Volume ID (vol-...)
VOL=$(aws ec2 create-volume \
  --availability-zone "$AZ" \
  --size 1 \
  --volume-type gp3 \
  --tag-specifications 'ResourceType=volume,Tags=[{Key=Project,Value=lab1}]' \
  --query VolumeId --output text)
echo "Volume created: $VOL"


# ---------------------------------------------------------------
# 4) Wait until the disk is ready
# ---------------------------------------------------------------
echo "Waiting for the volume to become available..."
aws ec2 wait volume-available --volume-ids "$VOL"


# ---------------------------------------------------------------
# 5) Attach (plug in) the disk to the server
# ---------------------------------------------------------------
#   --device /dev/sdf   name given to the disk.
#   Inside a t3 server it appears as /dev/nvme1n1 - that's normal.
aws ec2 attach-volume --volume-id "$VOL" --instance-id "$IID" \
  --device /dev/sdf > /dev/null

# Wait until it is fully attached
aws ec2 wait volume-in-use --volume-ids "$VOL"
echo "Volume $VOL attached to $IID"


# ---------------------------------------------------------------
# 6) Show the result
# ---------------------------------------------------------------
aws ec2 describe-volumes --volume-ids "$VOL" \
  --query "Volumes[0].[VolumeId,Size,State,Attachments[0].State]" \
  --output table

echo ""
echo "VOL=$VOL"
echo "Next: log in to the server and run 'lsblk' to see the new disk (nvme1n1)."
