#!/bin/bash
# ================================================================
#  launch-webserver.sh  -  CREATE AN EC2 WEB SERVER (ALL IN ONE)
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (not on the server):
#       bash launch-webserver.sh
#
#  This ONE file does everything:
#    Part A - writes the user data script (webserver.sh)
#    Part B - creates the EC2 server and checks the web page
#
#  Before running:
#    - "aws configure" done (region eu-north-1)
#    - key "aws-lab1" uploaded to AWS
#    - security group "lab1-cli-sg" exists (run create-sg.sh)
# ================================================================

# Stop the script if any command fails
set -e

# Region where the server is created
export AWS_DEFAULT_REGION=eu-north-1


# ================================================================
# PART A - CREATE THE USER DATA SCRIPT (webserver.sh)
# ================================================================
# Everything between <<'EOF' and EOF is saved into webserver.sh.
# That file is sent to the new server and runs AUTOMATICALLY
# (as root) the first time the server starts.
cat > webserver.sh <<'EOF'
#!/bin/bash
# --- Runs ON THE SERVER at first boot (Amazon Linux 2023) ---

# Install the nginx web server (-y = answer "yes" automatically)
dnf install -y nginx

# Get a temporary security token (valid 60 s) to ask AWS about
# this server. 169.254.169.254 = special AWS "metadata" address.
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 60")

# Ask AWS: "What is my Instance ID?"
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)

# Ask AWS: "Which Availability Zone am I in?"
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone)

# Create the web page that nginx shows to visitors
echo "<h1>Built by user data</h1><p>Instance: $IID</p><p>Zone: $AZ</p>" \
  > /usr/share/nginx/html/index.html

# Start nginx now AND start it automatically after every reboot
systemctl enable --now nginx
EOF
echo "Created webserver.sh (user data script)"


# ================================================================
# PART B - LAUNCH THE EC2 SERVER
# ================================================================

# 1) Find the security group ID by its name "lab1-cli-sg"
SG=$(aws ec2 describe-security-groups --group-names lab1-cli-sg \
  --query "SecurityGroups[0].GroupId" --output text)
echo "Security group: $SG"

# 2) Find the newest Amazon Linux 2023 image (operating system).
#    AWS keeps the latest image ID in this public SSM parameter.
AMI=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
echo "Image (AMI): $AMI"

# 3) Create the server:
#    --image-id            operating system (step 2)
#    --instance-type       server size (t3.micro = small / cheap)
#    --key-name            SSH key for logging in later
#    --security-group-ids  firewall (ports 22 + 80)
#    --user-data           script from Part A, runs at first boot
#    --tag-specifications  labels: Name=lab1-web-02, Project=lab1
#    --query               only print the new Instance ID
IID=$(aws ec2 run-instances \
  --image-id "$AMI" \
  --instance-type t3.micro \
  --key-name aws-lab1 \
  --security-group-ids "$SG" \
  --user-data file://webserver.sh \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=lab1-web-02},{Key=Project,Value=lab1}]' \
  --query "Instances[0].InstanceId" --output text)
echo "Instance created: $IID"

# 4) Wait until the server's state is "running"
echo "Waiting for the server to start..."
aws ec2 wait instance-running --instance-ids "$IID"

# 5) Get the server's public IP address
IP=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text)
echo "Public IP: $IP"

# 6) Wait 60 s so the user data can install nginx, then load the page
echo "Waiting 60 seconds for nginx to install..."
sleep 60
curl -s "http://$IP" || echo "(Page not ready yet - try again: curl http://$IP)"

# 7) Show how to open it and log in
echo ""
echo "Open in browser:  http://$IP"
echo "SSH login:        ssh -i ~/.ssh/aws-lab1 ec2-user@$IP"
