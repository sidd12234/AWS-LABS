#!/bin/bash
# ============================================================
# launch.sh  -  CREATE A NEW EC2 WEB SERVER FROM YOUR COMPUTER
# ------------------------------------------------------------
# Run this on YOUR Ubuntu computer (not on the server):
#     bash launch.sh
#
# Before running, make sure:
#   - "aws configure" is done (region = eu-north-1)
#   - webserver.sh is in the SAME folder as this file
#   - The key "aws-lab1" is uploaded to AWS
#   - The security group "lab1-cli-sg" exists
# ============================================================

# Stop the script immediately if any command fails
set -e

# Region where the server is created (same as your other lab scripts)
export AWS_DEFAULT_REGION=eu-north-1

# 0) If $SG is empty (e.g. new terminal), look up the security
#    group ID by its name "lab1-cli-sg"
if [ -z "$SG" ]; then
  SG=$(aws ec2 describe-security-groups --group-names lab1-cli-sg \
    --query "SecurityGroups[0].GroupId" --output text)
fi
echo "Using security group: $SG"

# 1) Find the newest Amazon Linux 2023 image (the operating system).
#    AWS keeps the latest image ID in this public SSM parameter.
AMI=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
echo "Using image (AMI): $AMI"

# 2) Create the server:
#    --image-id            -> operating system from step 1
#    --instance-type       -> size of server (t3.micro = small/cheap)
#    --key-name            -> SSH key used to log in later
#    --security-group-ids  -> firewall (allows ports 22 and 80)
#    --user-data           -> script that runs on first boot
#    --tag-specifications  -> labels: Name=lab1-web-02, Project=lab1
#    --query               -> only print the new Instance ID
IID=$(aws ec2 run-instances \
  --image-id "$AMI" \
  --instance-type t3.micro \
  --key-name aws-lab1 \
  --security-group-ids "$SG" \
  --user-data file://webserver.sh \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=lab1-web-02},{Key=Project,Value=lab1}]' \
  --query "Instances[0].InstanceId" --output text)
echo "Created instance: $IID"

# 3) Wait here until the server's state is "running"
echo "Waiting for the server to start..."
aws ec2 wait instance-running --instance-ids "$IID"

# 4) Get the server's public IP address
IP=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text)
echo "Public IP: $IP"

# 5) Wait 60 seconds so webserver.sh can finish installing nginx,
#    then download the web page to check it works
echo "Waiting 60 seconds for nginx to install..."
sleep 60
curl "http://$IP"

# 6) Show how to open it in a browser and how to log in
echo ""
echo "Open in browser:  http://$IP"
echo "SSH login:        ssh -i ~/.ssh/aws-lab1 ec2-user@$IP"
