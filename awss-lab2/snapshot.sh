#!/bin/bash
# ================================================================
#  snapshot.sh  -  BACK UP THE LAB DISK (EBS SNAPSHOT)
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (after add-disk.sh):
#       bash snapshot.sh
#
#  A snapshot is a saved copy (backup) of a disk, stored by AWS.
#  Later you can create a new disk from it if the original is lost.
# ================================================================

# Stop the script if any command fails
set -e

# Region (same as your other lab scripts)
export AWS_DEFAULT_REGION=eu-north-1


# ---------------------------------------------------------------
# 1) Find the disk to back up (if $VOL is not already set)
# ---------------------------------------------------------------
# Looks for the NEWEST disk tagged Project=lab1.
# sort_by(...CreateTime)[-1] = the most recently created one.
if [ -z "$VOL" ]; then
  VOL=$(aws ec2 describe-volumes \
    --filters "Name=tag:Project,Values=lab1" \
    --query "sort_by(Volumes,&CreateTime)[-1].VolumeId" --output text)
fi
if [ "$VOL" = "None" ] || [ -z "$VOL" ]; then
  echo "ERROR: no disk tagged Project=lab1. Run add-disk.sh first."
  exit 1
fi
echo "Disk to back up: $VOL"


# ---------------------------------------------------------------
# 2) Start the snapshot
# ---------------------------------------------------------------
#   --volume-id           the disk to copy (step 1)
#   --description         text you see in the Console
#   --tag-specifications  label Project=lab1 (cleanup finds it)
#   --query               only print the Snapshot ID (snap-...)
SNAP=$(aws ec2 create-snapshot \
  --volume-id "$VOL" \
  --description "lab1 data backup" \
  --tag-specifications 'ResourceType=snapshot,Tags=[{Key=Project,Value=lab1}]' \
  --query SnapshotId --output text)
echo "Snapshot started: $SNAP"


# ---------------------------------------------------------------
# 3) Wait until the backup is finished
# ---------------------------------------------------------------
# State goes "pending" -> "completed". For 1 GB this takes
# about 1-3 minutes.
echo "Waiting for the snapshot to complete..."
aws ec2 wait snapshot-completed --snapshot-ids "$SNAP"


# ---------------------------------------------------------------
# 4) Show the result as a table
# ---------------------------------------------------------------
# Columns: Snapshot ID | State (should be "completed") | Size in GB
aws ec2 describe-snapshots --snapshot-ids "$SNAP" \
  --query "Snapshots[0].[SnapshotId,State,VolumeSize]" \
  --output table

echo ""
echo "SNAP=$SNAP"
