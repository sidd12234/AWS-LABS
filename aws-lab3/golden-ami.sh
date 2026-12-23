#!/bin/bash
# ================================================================
#  golden-ami.sh  -  MAKE A "GOLDEN IMAGE" (AMI) OF YOUR SERVER
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (after launch-webserver.sh):
#       bash golden-ami.sh
#
#  An AMI (Amazon Machine Image) is a full copy of a server:
#  operating system + nginx + your web page + all its disks.
#  A "golden" AMI is a ready-made template: new servers started
#  from it are ready immediately - no need to install anything.
#
#  NOTE: the server REBOOTS while the image is made
#        (so the copy is clean). This takes a few minutes.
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
              "Name=instance-state-name,Values=running,stopped" \
    --query "Reservations[0].Instances[0].InstanceId" --output text)
fi
if [ "$IID" = "None" ] || [ -z "$IID" ]; then
  echo "ERROR: no server named lab1-web-02. Run launch-webserver.sh first."
  exit 1
fi
echo "Making an image of server: $IID"


# ---------------------------------------------------------------
# 2) Create the image (AMI)
# ---------------------------------------------------------------
#   --instance-id         the server to copy
#   --name                unique name with date+time,
#                         e.g. lab1-golden-20261222-1430
#                         $(date +%Y%m%d-%H%M) = today's date-time
#   --tag-specifications  label Project=lab1 on the image AND on the
#                         disk snapshots it creates (so cleanup
#                         can find and delete both)
#   --query ImageId       only print the new AMI ID (ami-...)
AMI_GOLD=$(aws ec2 create-image \
  --instance-id "$IID" \
  --name "lab1-golden-$(date +%Y%m%d-%H%M)" \
  --description "Lab1 golden image: Amazon Linux + nginx" \
  --tag-specifications \
      'ResourceType=image,Tags=[{Key=Project,Value=lab1}]' \
      'ResourceType=snapshot,Tags=[{Key=Project,Value=lab1}]' \
  --query ImageId --output text)
echo "Image started: $AMI_GOLD"


# ---------------------------------------------------------------
# 3) Wait until the image is ready
# ---------------------------------------------------------------
# State goes "pending" -> "available". Takes a few minutes.
# The server reboots during this step - that's normal.
echo "Waiting for the image to become available (a few minutes)..."
aws ec2 wait image-available --image-ids "$AMI_GOLD"


# ---------------------------------------------------------------
# 4) Show the result
# ---------------------------------------------------------------
aws ec2 describe-images --image-ids "$AMI_GOLD" \
  --query "Images[0].[ImageId,Name,State]" --output table

echo ""
echo "AMI_GOLD=$AMI_GOLD"
echo ""
echo "To start a new server from this golden image, use the same"
echo "run-instances command as before but with:"
echo "  --image-id $AMI_GOLD"
echo "(no --user-data needed - nginx is already installed inside)"
