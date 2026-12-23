# DevOps Lab 1: Amazon EC2 from Beginner to Advanced

Run web servers in AWS that **heal and scale themselves**, all driven from one control node, then manage them together with your home servers using **one Ansible playbook**.

```
                Internet
                   |
        +----------v-----------+
        |  Load balancer (ALB) |   lab1-alb  +  lab1-alb-sg (HTTP 80)
        +----------+-----------+
                   |  target group lab1-tg (health check "/")
        +----------+-----------+
        |                      |
  +-----v------+        +------v-----+
  | lab1-asg   |        | lab1-asg   |   Auto Scaling group: min 2, max 4
  | AZ a       |        | AZ b       |   built from launch template lab1-web-lt
  +------------+        +------------+   (golden AMI + page.sh)

  devops-control (192.168.100.10) --SSH / AWS API--> AWS
        |
        +--SSH--> node1 (Rocky, 192.168.100.11)
        +--SSH--> node2 (Ubuntu, 192.168.100.12)
```

## What you will learn

| Part | Level | Topics | Time |
| --- | --- | --- | --- |
| 0 | Setup | Free Tier rules, MFA, zero-spend budget | 15 min |
| 1 | Beginner | Console launch, key pairs, security groups, SSH, nginx, stop vs terminate | 1 h |
| 2 | Intermediate | AWS CLI, user data, EBS volumes, snapshots, restore, Elastic IP | 2 h |
| 3 | Advanced | Golden AMI, launch template, load balancer, Auto Scaling, hybrid Ansible | 3 h |

The full step-by-step guide is in **`DevOps Lab 1 Amazon EC2 from Beginner to Advanced.pdf`**.

## Requirements

- An AWS account (Free Tier is enough if you use `t3.micro` and clean up the same day)
- A control node with internet access (`devops-control`, 192.168.100.10)
- Two local nodes reachable by SSH: node1 (Rocky) and node2 (Ubuntu)
- One AWS Region used for everything. The examples use **`eu-north-1`** (Stockholm). Change `AWS_DEFAULT_REGION` at the top of each script if you use another.

## Files

| File | Runs on | What it does | Lab step |
| --- | --- | --- | --- |
| `create-sg.sh` | control node | Creates security group `lab1-cli-sg` (SSH from your IP, HTTP from anyone) | 2.3 |
| `webserver.sh` | the new instance (user data) | Installs nginx and writes a page with the instance ID and zone | 2.4 |
| `launch.sh` | control node | Launches `lab1-web-02` with `webserver.sh` and tests the page | 2.4 |
| `launch-webserver.sh` | control node | Same as `launch.sh`, but writes `webserver.sh` itself (one file) | 2.4 |
| `add-disk.sh` | control node | Creates a 1 GB gp3 volume and attaches it to `lab1-web-02` | 2.5 |
| `snapshot.sh` | control node | Takes a snapshot of the lab volume | 2.6 |
| `elastic-ip.sh` | control node | Attaches an Elastic IP, proves it survives stop/start, then releases it | 2.7 |
| `lab1.sh` | control node | Part 2 in one script (launch, disk, snapshot, Elastic IP), pausing between parts | 2.4 to 2.7 |
| `golden-ami.sh` | control node | Bakes the golden AMI from `lab1-web-02` (without the data disk) | 3.1 |
| `launch-template.sh` | control node | Writes `page.sh` and creates launch template `lab1-web-lt` | 3.2 |
| `part3-alb-asg.sh` | control node | CLI version of the console steps: target group, ALB, Auto Scaling group, lock-down, test | 3.3 to 3.4 |
| `cleanup-lab1.sh` | control node | Deletes everything from Parts 1 to 3, in the right order, then checks for leftovers | Cleanup |

Use **either** `lab1.sh` **or** the single-step scripts (`launch-webserver.sh`, `add-disk.sh`, ...), not both, or you create duplicate resources.

## Quick start

```bash
# 1. One-time setup on the control node
mkdir -p ~/.ssh && chmod 700 ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/aws-lab1 -C "aws-lab1"    # key for AWS
ssh-keygen -t ed25519                                    # key for node1/node2
aws configure                                            # keys, Region (eu-north-1), json
aws sts get-caller-identity                              # proves the CLI works
aws ec2 import-key-pair --key-name aws-lab1 --public-key-material fileb://~/.ssh/aws-lab1.pub

# 2. Part 2
bash create-sg.sh
bash launch-webserver.sh
bash add-disk.sh          # then format and mount /data on the instance (guide 2.5)
bash snapshot.sh
bash elastic-ip.sh        # optional

# 3. Part 3
bash golden-ami.sh
bash launch-template.sh
bash part3-alb-asg.sh     # or do 3.3 in the console

# 4. Same day: delete everything
bash cleanup-lab1.sh
```

Part 1 (the console launch of `lab1-web-01`) and Part 3.5 (Ansible) are done by hand. See the guide.

## Ansible (Part 3.5)

```bash
mkdir -p ~/ansible-lab && cd ~/ansible-lab
ssh-copy-id <your-user>@192.168.100.11     # replace <your-user> with your login name
ssh-copy-id <your-user>@192.168.100.12
ssh -i ~/.ssh/aws-lab1 ec2-user@<IP-of-lab1-web-02> exit   # answer "yes" once
```

`inventory.ini`:

```ini
[onprem]
node1 ansible_host=192.168.100.11
node2 ansible_host=192.168.100.12

[aws]
lab1-web-02 ansible_host=<PUBLIC-IP-OF-lab1-web-02> ansible_user=ec2-user ansible_ssh_private_key_file=~/.ssh/aws-lab1

[all:vars]
ansible_user=<your-user>
ansible_python_interpreter=auto_silent
```

`baseline.yml`:

```yaml
- name: Same baseline everywhere
  hosts: all
  become: true
  tasks:
    - name: Install common tools
      ansible.builtin.package:
        name: [htop, chrony, git]
        state: present

    - name: Login banner
      ansible.builtin.copy:
        dest: /etc/motd
        content: "{{ inventory_hostname }} ({{ ansible_distribution }}) - managed from devops-control 192.168.100.10\n"
```

```bash
ansible all -i inventory.ini -m ping
ansible node1 -i inventory.ini -b -K -m dnf -a "name=epel-release state=present"   # htop on Rocky
ansible-playbook -i inventory.ini baseline.yml -K
ansible-playbook -i inventory.ini baseline.yml -K    # 2nd run: changed=0 (idempotent)
```

## Checkpoints

- **Part 1:** `ssh lab1-web` works, the page opens, and you can explain why the public IP changed after stop/start.
- **Part 2:** `aws sts get-caller-identity` works, `lab1-web-02` served its page with no SSH login, `/data` survives a reboot, and `notes.txt` was restored from a snapshot.
- **Part 3:** the ALB address shows two different instances, a terminated instance was replaced automatically, and one playbook configured node1, node2 and an EC2 instance.

## Cost warnings

These cost money if you leave them running. **Run `cleanup-lab1.sh` the same day.**

- The **Application Load Balancer** (billed per hour)
- **Elastic IPs** and public IPv4 addresses (billed per hour)
- **EBS volumes** you attached yourself (not deleted with the instance)
- **Snapshots and AMIs** (storage keeps billing)
- Any instance type that is not Free Tier eligible

The cleanup script lists everything it found and deletes nothing until you type `yes`. It does not touch resources without the `Project=lab1` tag, except instances named `lab1-web-01` / `lab1-web-02`.

## Common problems

| Symptom | Fix |
| --- | --- |
| Commands fail with *Unknown options* or an empty value | One command per line; restore lost variables (`$SG`, `$IID`...) with the "get it back" commands in the guide |
| `ssh` times out | Your home IP changed: run `bash create-sg.sh` again |
| *LoadBalancerNotFound* | Your ALB has another name: `aws elbv2 describe-load-balancers --query "LoadBalancers[].LoadBalancerName"` |
| Listener shows *Not reachable* | The ALB must use only `lab1-alb-sg` (Security tab > Edit) |
| Only one instance ID, or 502/503 | Check target health in `lab1-tg`; see guide 3.4 step 2 |
| lab1-web-02's page no longer opens | Expected after step 3.3 D: use the load balancer address |
| Scaling test adds no servers | Stress **both** servers for 20 minutes; check the policy and Max = 4 |
| Ansible *Missing sudo password* | Add `-K` |

More fixes are in the Troubleshooting table of the guide.
