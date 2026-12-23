#!/bin/bash
# ================================================================
#  launch-template.sh  -  LAB 3.3: CREATE A LAUNCH TEMPLATE
# ----------------------------------------------------------------
#  Run on YOUR Ubuntu computer (after golden-ami.sh):
#       bash launch-template.sh
#
#  A launch template is a saved "recipe" for a server:
#  which image, size, key, firewall, start-up script and tags.
#  Auto Scaling uses this recipe to create servers by itself.
#
#  It uses your GOLDEN AMI, which already has nginx installed,
#  so the start-up script only needs to write the web page.
# ================================================================

# Stop the script if any command fails
set -e

# Region (same as your other lab scripts)
export AWS_DEFAULT_REGION=eu-north-1


# ---------------------------------------------------------------
# 1) Find the golden AMI (if $AMI_GOLD is not already set)
# ---------------------------------------------------------------
# Takes your NEWEST image tagged Project=lab1
if [ -z "$AMI_GOLD" ]; then
  AMI_GOLD=$(aws ec2 describe-images --owners self \
    --filters "Name=tag:Project,Values=lab1" "Name=state,Values=available" \
    --query "sort_by(Images,&CreationDate)[-1].ImageId" --output text)
fi
if [ "$AMI_GOLD" = "None" ] || [ -z "$AMI_GOLD" ]; then
  echo "ERROR: no golden AMI found. Run golden-ami.sh first."
  exit 1
fi
echo "Golden AMI: $AMI_GOLD"


# ---------------------------------------------------------------
# 2) Find the security group (firewall) by name
# ---------------------------------------------------------------
SG=$(aws ec2 describe-security-groups --group-names lab1-cli-sg \
  --query "SecurityGroups[0].GroupId" --output text)
echo "Security group: $SG"


# ---------------------------------------------------------------
# 3) Write the start-up script (page.sh)
# ---------------------------------------------------------------
# This runs on EVERY new server Auto Scaling creates.
# nginx is already in the golden AMI, so we only replace the
# web page - each server shows its OWN ID and zone. That lets
# you see which server answered when you refresh the page.
cat > page.sh <<'EOF'
#!/bin/bash
# --- Runs ON EACH NEW SERVER at first boot ---

# Get a temporary security token (valid 60 s) to ask AWS about
# this server (169.254.169.254 = AWS metadata address)
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 60")

# Ask AWS: "What is my Instance ID?"
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)

# Ask AWS: "Which Availability Zone am I in?"
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone)

# Replace the web page with this server's own details
echo "<h1>Auto Scaling demo</h1><p>Served by $IID in $AZ</p>" \
  > /usr/share/nginx/html/index.html
EOF
echo "Created page.sh (start-up script)"


# ---------------------------------------------------------------
# 4) Build the template settings as a JSON file
# ---------------------------------------------------------------
#   ImageId           golden AMI (step 1)
#   InstanceType      server size (t3.micro)
#   KeyName           SSH key for logging in
#   SecurityGroupIds  firewall (step 2)
#   UserData          page.sh, encoded in base64
#                     (AWS requires base64 inside templates;
#                      -w0 = all on one line)
#   TagSpecifications every new server gets the labels
#                     Name=lab1-asg and Project=lab1
USERDATA=$(base64 -w0 page.sh)

cat > lt-data.json <<EOF
{
  "ImageId": "$AMI_GOLD",
  "InstanceType": "t3.micro",
  "KeyName": "aws-lab1",
  "SecurityGroupIds": ["$SG"],
  "UserData": "$USERDATA",
  "TagSpecifications": [
    {
      "ResourceType": "instance",
      "Tags": [
        {"Key": "Name",    "Value": "lab1-asg"},
        {"Key": "Project", "Value": "lab1"}
      ]
    }
  ]
}
EOF
echo "Created lt-data.json (template settings)"


# ---------------------------------------------------------------
# 5) Create the launch template in AWS
# ---------------------------------------------------------------
#   --launch-template-name  name used later by Auto Scaling
#   --launch-template-data  settings from the JSON file (step 4)
#   --tag-specifications    label the template itself Project=lab1
aws ec2 create-launch-template \
  --launch-template-name lab1-web-lt \
  --launch-template-data file://lt-data.json \
  --tag-specifications 'ResourceType=launch-template,Tags=[{Key=Project,Value=lab1}]' \
  --query "LaunchTemplate.[LaunchTemplateId,LaunchTemplateName,LatestVersionNumber]" \
  --output table

echo ""
echo "Launch template 'lab1-web-lt' is ready for Auto Scaling."
