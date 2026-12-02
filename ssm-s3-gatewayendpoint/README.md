# AWS SSM Session Manager + S3 Gateway Endpoint Demo

## Overview

This repository shows how to use AWS Systems Manager Session Manager to get a shell on private EC2 instances with no SSH keys, no bastion host, and no internet access. Everything is built with Terraform in **ap-northeast-1 (Tokyo)**.

## What This Repository Is About

- **Secure remote access**: connect to private EC2 instances through Session Manager without exposing them to the internet
- **No SSH, no bastion, no NAT**: the VPC has no internet gateway and no NAT gateway
- **Custom AMI integration**: instance01 uses a Packer-built Ubuntu AMI with the SSM Agent removed, and installs the agent at boot through user data
- **Interface VPC endpoints**: private connectivity to `ssm`, `ssmmessages` and `ec2messages`
- **S3 gateway endpoint**: free, private S3 access used to download the SSM Agent package

## Architecture

**Diagram:** [Open the architecture diagram in Excalidraw](https://link.excalidraw.com/l/AIuuNlh2FYz/2XIEajsitgy)

How it works:

1. **instance01** boots and its user data downloads `amazon-ssm-agent.deb` from the `amazon-ssm-ap-northeast-1` S3 bucket. The S3 prefix-list route in each private route table sends that traffic to the **S3 gateway endpoint**, so no internet access is needed.
2. The SSM Agent on each instance registers with Systems Manager over HTTPS (443) through the **interface endpoint ENIs** (AWS PrivateLink).
3. You run `aws ssm start-session` from your laptop, and IAM authorizes the request.
4. Systems Manager opens the shell channel over `ssmmessages`, back through the same interface endpoints.

Interface endpoints and gateway endpoints work differently:

- **Interface endpoints** (`ssm`, `ssmmessages`, `ec2messages`) create ENIs in each private subnet and use AWS PrivateLink. Private DNS is enabled, so the standard service hostnames resolve to the ENI IPs.
- **The S3 gateway endpoint** creates no ENIs. It adds an S3 prefix-list route (`pl-xxxx -> vpce-...`) to each private route table and sends S3 traffic over the AWS backbone.
- A gateway endpoint only reaches S3 buckets **in the same region** as the VPC. That is why user data downloads from `amazon-ssm-ap-northeast-1`.

## Terraform Resources

### Networking ([fe-vpc.tf](fe-vpc.tf))

| Resource | Details |
| --- | --- |
| `aws_vpc.frontend_vpc` | `frontend-vpc`, `10.0.0.0/16`, DNS support and DNS hostnames enabled |
| `aws_subnet.frontend_private_subnet01` | `10.0.253.0/24`, ap-northeast-1a |
| `aws_subnet.frontend_private_subnet02` | `10.0.254.0/24`, ap-northeast-1c |
| `aws_subnet.frontend_private_subnet03` | `10.0.255.0/24`, ap-northeast-1d |
| `aws_route_table.frontend_private_rtb01/02/03` | One route table per private subnet. Only the `local` route and the S3 gateway endpoint route |

The public subnets, internet gateway, NAT gateway and their routes are commented out. The VPC has no path to the internet.

### IAM ([session-manager.tf](session-manager.tf))

| Resource | Details |
| --- | --- |
| `aws_iam_role.session_manager_role` | `frontend-session-manager-role`, assumed by `ec2.amazonaws.com` |
| `aws_iam_role_policy_attachment.session_manager_policy` | `AmazonSSMManagedInstanceCore` |
| `aws_iam_instance_profile.session_manager_profile` | `frontend-session-manager-profile`, attached to all three instances |

### Security groups ([session-manager.tf](session-manager.tf))

| Security group | Rules |
| --- | --- |
| `frontend-session-manager-sg` (EC2 instances) | Egress TCP 443 to `frontend-vpc-endpoint-sg`<br>Egress TCP 443 to `0.0.0.0/0` (S3 via the gateway endpoint)<br>No ingress rules |
| `frontend-vpc-endpoint-sg` (interface endpoint ENIs) | Ingress TCP 443 from `10.0.0.0/16`<br>Egress all |

### VPC endpoints

| Resource | Type | Details |
| --- | --- | --- |
| `aws_vpc_endpoint.ssm` | Interface | `com.amazonaws.ap-northeast-1.ssm`, ENIs in all 3 private subnets, private DNS on |
| `aws_vpc_endpoint.ssm_messages` | Interface | `com.amazonaws.ap-northeast-1.ssmmessages`, ENIs in all 3 private subnets, private DNS on |
| `aws_vpc_endpoint.ec2_messages` | Interface | `com.amazonaws.ap-northeast-1.ec2messages`, ENIs in all 3 private subnets, private DNS on |
| `aws_vpc_endpoint.s3_gateway` | Gateway | `com.amazonaws.ap-northeast-1.s3`, associated with `rtb01`, `rtb02` and `rtb03` ([s3-gateway-endpoint.tf](s3-gateway-endpoint.tf)) |

### EC2 instances ([fe-private-instances.tf](fe-private-instances.tf))

All three instances are `t2.micro`, have no public IP, and use `frontend-session-manager-profile` and `frontend-session-manager-sg`.

| Instance | Subnet | AMI | SSM Agent |
| --- | --- | --- | --- |
| `frontend-private-instance01` | private-subnet01 (1a) | Custom Ubuntu 24.04 AMI, built with Packer in [amis/](amis/) with the agent snap removed. Looked up as the newest `ec-ubuntu-no-ssm-agent-*` AMI owned by your account (`owners = ["self"]`) | Installed at boot by user data: `wget` the `.deb` from `https://s3.ap-northeast-1.amazonaws.com/amazon-ssm-ap-northeast-1/latest/debian_amd64/amazon-ssm-agent.deb`, then `dpkg -i` and `systemctl enable --now`. Log: `/var/log/user-data.log` |
| `frontend-private-instance02` | private-subnet02 (1c) | Latest Canonical Ubuntu 24.04 (`ubuntu-noble-24.04-amd64-server-*`) | Pre-installed (snap) |
| `frontend-private-instance03` | private-subnet03 (1d) | Latest Amazon Linux 2 (`amzn2-ami-hvm-2.0*-x86_64-gp2`) | Pre-installed |

### Custom AMI ([amis/](amis/))

The Packer template builds `ec-ubuntu-no-ssm-agent-<timestamp>` in ap-northeast-1. It starts from the latest Canonical Ubuntu 24.04 image and runs `sudo snap remove amazon-ssm-agent`, which gives an AMI without the SSM Agent to test the user data install.

```bash
cd amis
packer build -var-file="variables.pkrvars.hcl" .
```

### Outputs ([outputs.tf](outputs.tf))

| Output | Description |
| --- | --- |
| `instance_ids` | Instance ID of instance01 (instance02/03 are commented out) |
| `session_manager_commands` | Ready-to-run `aws ssm start-session` command for instance01 |
| `session_manager_role_arn` | ARN of the Session Manager IAM role |
| `vpc_endpoints` | IDs of the `ssm`, `ssm_messages` and `ec2_messages` endpoints |

## Variables ([variables.tf](variables.tf))

| Variable | Default |
| --- | --- |
| `region` | `ap-northeast-1` |
| `frontend_vpc_address_space` | `10.0.0.0/16` |
| `frontend_private_subnet_cidr` | `["10.0.253.0/24", "10.0.254.0/24", "10.0.255.0/24"]` |
| `frontend_public_subnet_cidr` | `["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]` (not used, public subnets are commented out) |
| `frontend_prefix` | `frontend` |
| `frontend_environment` | `dev` |
| `fe_instance_type` | `t2.micro` |

## Key Features

1. **Private instance access**: no SSH keys, no bastion host, no inbound security group rules, and IAM-based access control
2. **Custom AMI support**: the SSM Agent is installed automatically through user data, downloaded via the S3 gateway endpoint
3. **Cost**: the S3 gateway endpoint is free. The three interface endpoints are billed per AZ-hour and per GB
4. **Security**: instance egress to the endpoints is limited to the endpoint security group, and the VPC has no internet gateway or NAT

## Usage

1. **Build the custom AMI** (needed first, because instance01 looks up this AMI in your account)

   ```bash
   cd amis
   packer build -var-file="variables.pkrvars.hcl" .
   cd ..
   ```

2. **Deploy the infrastructure**

   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. **Connect to an instance**

   ```bash
   terraform output session_manager_commands
   aws ssm start-session --target <instance-id> --region ap-northeast-1
   ```

   To find the instance02 and instance03 IDs (not in the outputs):

   ```bash
   aws ec2 describe-instances --region ap-northeast-1 \
     --filters "Name=tag:environment,Values=dev" "Name=instance-state-name,Values=running" \
     --query "Reservations[].Instances[].[Tags[?Key=='Name']|[0].Value,InstanceId,PrivateIpAddress]" \
     --output table
   ```

See [notes.md](notes.md) for plugin installation, sample sessions, and how to check the SSM Agent.

## Prerequisites

- AWS CLI configured with credentials for ap-northeast-1
- Session Manager plugin installed locally (see [notes.md](notes.md))
- Terraform >= 1.12, AWS provider >= 6.0
- Packer (only to rebuild the custom AMI)
- IAM permissions for EC2, VPC, IAM and SSM

## Clean Up

```bash
terraform destroy
```

This removes all the resources and stops the interface endpoint charges. Packer creates the custom AMI outside Terraform, so delete it separately:

```bash
AMI=$(aws ec2 describe-images --owners self --filters "Name=name,Values=ec-ubuntu-no-ssm-agent-*" --query "Images[0].ImageId" --output text)
SNAP=$(aws ec2 describe-images --image-ids $AMI --query "Images[0].BlockDeviceMappings[0].Ebs.SnapshotId" --output text)
aws ec2 deregister-image --image-id $AMI
aws ec2 delete-snapshot --snapshot-id $SNAP
```
