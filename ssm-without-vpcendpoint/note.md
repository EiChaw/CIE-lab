# Lab Note: SSM Session Manager without VPC Endpoints (via NAT Gateway)

Connect to **private EC2 instances** with AWS Systems Manager Session Manager. **No SSH keys, no bastion host and no inbound ports** are needed.
This lab uses **no VPC interface endpoints**. The SSM Agent reaches the **public SSM endpoints** through a **NAT Gateway**.

- Region: `ap-northeast-1` (Tokyo)
- Tools: Terraform `>= 1.12`, AWS provider `>= 6.0.0`, AWS CLI + Session Manager plugin
- State: local (`terraform.tfstate`)

---

## 1. Architecture

```
Laptop (AWS CLI + Session Manager plugin)
        │ aws ssm start-session
        ▼
  AWS SSM public endpoints (ssm / ssmmessages / ec2messages)
        ▲
        │ HTTPS 443 (over the internet)
┌───────┼─────────────── VPC 10.0.0.0/16 (frontend-vpc) ───────────────────┐
│       │                                                                  │
│  Internet Gateway (frontend-internet-gateway)                            │
│       ▲                                                                  │
│  ┌────┴──────────── Public subnets (frontend-public-rtb: 0.0.0.0/0 → IGW)│
│  │ 10.0.1.0/24 (1a)   10.0.2.0/24 (1c)   10.0.3.0/24 (1d)                │
│  │ NAT Gateway (10.0.1.125 / EIP 57.182.231.249)                         │
│  └────▲─────────────────────────────────────────────────────────────────┘
│       │ 0.0.0.0/0 → NAT (private-rtb01/02/03)                            │
│  ┌────┴────────────┐  ┌─────────────────┐  ┌─────────────────┐           │
│  │ private-sub01   │  │ private-sub02   │  │ private-sub03   │           │
│  │ 10.0.253.0/24 1a│  │ 10.0.254.0/24 1c│  │ 10.0.255.0/24 1d│           │
│  │ instance01      │  │ instance02      │  │ (instance03 off)│           │
│  │ 10.0.253.69     │  │ 10.0.254.90     │  │                 │           │
│  └─────────────────┘  └─────────────────┘  └─────────────────┘           │
└──────────────────────────────────────────────────────────────────────────┘
```

**Traffic path:** SSM Agent on EC2 → private route table → NAT Gateway → IGW → public SSM endpoints → Session Manager → your laptop.

---

## 2. Source code map

| File | What it creates |
|---|---|
| `fe-vpc.tf` | VPC, 3 public + 3 private subnets, IGW, public route table, EIP + NAT Gateway, 3 private route tables with `0.0.0.0/0 → NAT` |
| `session-manager.tf` | IAM role + `AmazonSSMManagedInstanceCore` + instance profile, EC2 security group (egress all). The VPC endpoint resources are **commented out** |
| `fe-private-instances.tf` | Ubuntu 24.04 AMI lookup + 2 private EC2 instances (instance03 is commented out) |
| `outputs.tf` | `instance_ids`, `session_manager_commands`, `session_manager_role_arn` (the `vpc_endpoints` output is commented out) |
| `variables.tf` | region `ap-northeast-1`, CIDRs, prefix `frontend`, env `dev`, `t2.micro` |

---

## 3. Deployed resources (from `terraform.tfstate`)

### Network

| Resource | Name (tag) | ID | CIDR / AZ |
|---|---|---|---|
| VPC | `frontend-vpc` | `vpc-05180fea47c51a0ca` | `10.0.0.0/16` |
| Public subnet 01 | `frontend-public-subnet01-ap-northeast-1` | `subnet-07a53d6135898a845` | `10.0.1.0/24` / 1a |
| Public subnet 02 | `frontend-public-subnet02-ap-northeast-1` | `subnet-0df5d917fbeff6053` | `10.0.2.0/24` / 1c |
| Public subnet 03 | `frontend-public-subnet03-ap-northeast-1` | `subnet-0f9707150b2f447dc` | `10.0.3.0/24` / 1d |
| Private subnet 01 | `frontend-private-subnet01-ap-northeast-1` | `subnet-0d1e0bb04353d4651` | `10.0.253.0/24` / 1a |
| Private subnet 02 | `frontend-private-subnet02-ap-northeast-1` | `subnet-07a5f9a8a2d0cb09a` | `10.0.254.0/24` / 1c |
| Private subnet 03 | `frontend-private-subnet03-ap-northeast-1` | `subnet-04ec2ac580359b964` | `10.0.255.0/24` / 1d |
| Internet Gateway | `frontend-internet-gateway` | `igw-0be36df7bc22ff85f` | – |
| Elastic IP | `frontend-natgw-eip-ap-northeast-1` | `eipalloc-0a536e5b0fedd48f3` | `57.182.231.249` |
| NAT Gateway | `frontend-natgw-ap-northeast-1` | `nat-0e7444f541dcb558d` | in public-subnet01, private IP `10.0.1.125` |

### Route tables

| Route table | ID | Routes | Subnets |
|---|---|---|---|
| `frontend-public-rtb` | `rtb-017765bfb2b5c1080` | `0.0.0.0/0 → igw-0be36df7bc22ff85f` | public 01/02/03 |
| `frontend-private-rtb01` | `rtb-01509ca4b9f6417df` | `0.0.0.0/0 → nat-0e7444f541dcb558d` | private 01 |
| `frontend-private-rtb02` | `rtb-013cbb4fe80a077eb` | `0.0.0.0/0 → nat-0e7444f541dcb558d` | private 02 |
| `frontend-private-rtb03` | `rtb-07f08dab7061a5b90` | `0.0.0.0/0 → nat-0e7444f541dcb558d` | private 03 |

> Private routes are created with separate `aws_route` resources, not inline `route {}` blocks. Mixing the two styles makes Terraform fight over the routes.

### IAM and security

| Resource | Name / ID | Detail |
|---|---|---|
| IAM role | `frontend-session-manager-role` | Trusted by `ec2.amazonaws.com` |
| Policy attachment | `AmazonSSMManagedInstanceCore` | AWS managed policy for SSM |
| Instance profile | `frontend-session-manager-profile` | Attached to both instances |
| Security group | `frontend-session-manager-sg` (`sg-06e5ac4b1a26e0109`) | **No inbound rules**, egress rule below |
| SG egress rule | `sgr-0c8b1ca74e330f22b` | All protocols → `0.0.0.0/0` (to reach public SSM endpoints via the NAT Gateway) |

### EC2 instances

| Instance | ID | AZ | Private IP | AMI | Type |
|---|---|---|---|---|---|
| `frontend-private-instance01` | `i-0279e95ee1f9997dc` | ap-northeast-1a | `10.0.253.69` | `ami-0916a5bca917d00e1` | t2.micro |
| `frontend-private-instance02` | `i-08749b134bfb98ffc` | ap-northeast-1c | `10.0.254.90` | `ami-0916a5bca917d00e1` | t2.micro |

AMI: `ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-20261129` (Canonical Ubuntu 24.04). The **SSM Agent is pre-installed** as a snap.

---

## 4. Deploy

```bash
terraform init
terraform fmt
terraform validate
terraform plan
terraform apply
```

---

## 5. Terraform outputs

```hcl
instance_ids = {
  "instance01" = "i-0279e95ee1f9997dc"
  "instance02" = "i-08749b134bfb98ffc"
}
session_manager_commands = {
  "instance01" = "aws ssm start-session --target i-0279e95ee1f9997dc"
  "instance02" = "aws ssm start-session --target i-08749b134bfb98ffc"
}
session_manager_role_arn = "arn:aws:iam::xxxxxxxxxxxx:role/frontend-session-manager-role"
```

---

## 6. Connect with Session Manager

### Install the Session Manager plugin (macOS, Apple Silicon)

Docs: https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-macos-overview.html

```bash
curl "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/mac_arm64/session-manager-plugin.pkg" -o "session-manager-plugin.pkg"
sudo installer -pkg session-manager-plugin.pkg -target /
sudo ln -s /usr/local/sessionmanagerplugin/bin/session-manager-plugin /usr/local/bin/session-manager-plugin
rm -f session-manager-plugin.pkg
session-manager-plugin --version
```

### Connect to instance01

```
$ aws ssm start-session --target i-0279e95ee1f9997dc
$ hostname
ip-10-0-253-69
$ ip addr show enX0
    inet 10.0.253.69/24 metric 100 brd 10.0.253.255 scope global dynamic enX0
```

### Connect to instance02

```
$ aws ssm start-session --target i-08749b134bfb98ffc
$ hostname
ip-10-0-254-90
$ snap list amazon-ssm-agent
Name              Version     Rev    Tracking       Publisher            Notes
amazon-ssm-agent  3.3.4793.0  13349  latest/stable  aws-snap-publisher✓  classic
$ ip addr show enX0
    inet 10.0.254.90/24 metric 100 brd 10.0.254.255 scope global dynamic enX0
```

### Verification results ✅

#### 1. Private instance reaches the internet through the NAT Gateway

Run this **inside the SSM session**, not on your laptop:

```
$ curl -s https://checkip.amazonaws.com
57.182.231.249
```

✅ The result matches the NAT Gateway Elastic IP (`57.182.231.249`), so outbound traffic from the private subnet goes through the NAT Gateway.

> On your laptop, the same command shows your home or office ISP IP instead.

#### 2. Both instances are registered with SSM (run on your laptop)

```
$ aws ssm describe-instance-information \
  --query "InstanceInformationList[].[InstanceId,PingStatus,PlatformName,AgentVersion]" \
  --output table --region ap-northeast-1
-----------------------------------------------------------
|               DescribeInstanceInformation               |
+----------------------+---------+---------+--------------+
|  i-0279e95ee1f9997dc |  Online |  Ubuntu |  3.3.4793.0  |
|  i-08749b134bfb98ffc |  Online |  Ubuntu |  3.3.4793.0  |
+----------------------+---------+---------+--------------+
```

✅ Both instances are `Online` with SSM Agent `3.3.4793.0`. The agent reaches the **public SSM endpoints through the NAT Gateway**, without any VPC endpoints.

#### Summary

| Check | Expected | Result |
|---|---|---|
| Session to instance01 | Shell opens, hostname `ip-10-0-253-69` | ✅ |
| Session to instance02 | Shell opens, hostname `ip-10-0-254-90` | ✅ |
| Outbound IP from instance | NAT EIP `57.182.231.249` | ✅ `57.182.231.249` |
| SSM registration | Both `Online` | ✅ Both `Online`, agent `3.3.4793.0` |

---

## 7. Key learning points

### Two ways for the SSM Agent to reach SSM

| | **This lab: NAT Gateway** | Other lab: VPC interface endpoints |
|---|---|---|
| Path | EC2 → NAT → IGW → public SSM endpoints | EC2 → interface endpoint ENI (PrivateLink) |
| Needs public subnet + IGW + NAT | Yes | No |
| Needs `ssm`, `ssmmessages`, `ec2messages` endpoints | No | Yes |
| Internet access from EC2 | Yes (outbound only) | No |
| Security group egress | `0.0.0.0/0` | 443 to the endpoint SG only (least privilege) |
| Cost | NAT Gateway hourly + per-GB + EIP | Each endpoint hourly per AZ + per-GB |

### What Session Manager always needs

1. **SSM Agent** running on the instance (pre-installed on the Ubuntu 24.04 AMI).
2. **IAM instance profile** with `AmazonSSMManagedInstanceCore`.
3. **Outbound HTTPS 443** to the SSM, SSM Messages and EC2 Messages endpoints, through a NAT Gateway (this lab) **or** VPC endpoints.
4. **No inbound rules.** The agent connects outbound, so port 22 stays closed.

---

## 8. Troubleshooting

| Problem | Check |
|---|---|
| `TargetNotConnected` | Wait 2–5 minutes after launch. Check the instance profile, the NAT route in the private route table, and that the NAT Gateway is `available` |
| `SessionManagerPlugin is not found` | Install the plugin (section 6) |
| Instance not in Fleet Manager | Check that the SG egress allows 443 and that the private route table has `0.0.0.0/0 → nat-...` |
| Wrong region | `aws configure get region` should be `ap-northeast-1`, or add `--region ap-northeast-1` |

---

## 9. Clean up

```bash
terraform destroy
```

The NAT Gateway and Elastic IP are **billed every hour**, so destroy them as soon as you finish the lab.
