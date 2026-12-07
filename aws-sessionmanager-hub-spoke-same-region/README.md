# Hub & Spoke Session Manager Lab: single region (ap-northeast-1)

Private EC2 instances in two **spoke VPCs** reach Systems Manager and S3 through interface endpoints that live **only in a hub VPC**. The VPCs are connected by VPC peering. No VPC has an internet gateway, a NAT gateway, SSH or a bastion.

Step 1 of the hub/spoke series: everything is in **one region (Tokyo)**. The staged layout leaves room for a multi-region step later.

## Architecture

![Architecture](./architecture.png)

```
                 ┌──────────────────── hub-vpc 10.0.0.0/16 ────────────────────┐
                 │  Interface endpoints (private DNS OFF), 2 AZs:              │
                 │    ssm · ssmmessages · ec2messages · s3                     │
                 │  SG: 443 from 10.0/16, 10.1/16, 10.2/16                     │
                 └──────────▲──────────────────────────────────▲──────────────┘
                     pcx    │                                  │    pcx
      ┌──── spoke1-vpc 10.1.0.0/16 ────┐          ┌──── spoke2-vpc 10.2.0.0/16 ────┐
      │ spoke1-instance                │          │ spoke2-instance                │
      │ custom AMI, no SSM Agent       │          │ stock Ubuntu 24.04             │
      │ user data: wget agent from S3  │          │ (agent preinstalled)           │
      └────────────────────────────────┘          └────────────────────────────────┘
      (spoke1 and spoke2 are NOT peered: peering is not transitive)

 Route 53 private hosted zones (associated with hub + spoke1 + spoke2):
   ssm.ap-northeast-1.amazonaws.com          A alias → hub ssm endpoint
   ssmmessages.ap-northeast-1.amazonaws.com  A alias → hub ssmmessages endpoint
   ec2messages.ap-northeast-1.amazonaws.com  A alias → hub ec2messages endpoint
   s3.ap-northeast-1.amazonaws.com (+ *.)    A alias → hub s3 endpoint
```

### Why private DNS is OFF and self-managed zones are used

With `private_dns_enabled = true`, AWS creates a **hidden, AWS-managed** private hosted zone that is attached **only to the endpoint's own VPC**. Peered spokes cannot see it, so inside a spoke `ssm.ap-northeast-1.amazonaws.com` would still resolve to public IPs, which are unreachable with no internet.

So the endpoints are created with private DNS **off**. Terraform creates our own private hosted zone for each standard service name, with an alias record pointing at the endpoint, and associates that zone with **every** VPC. Every VPC then resolves the normal AWS hostnames to the hub ENI IPs, and the traffic travels over peering.

### Why S3 uses an interface endpoint here (not a gateway endpoint)

A **gateway** endpoint is a route-table target (`pl-xxxx → vpce-…`) that works **only for traffic that starts in its own VPC**. AWS does not let traffic from a peered VPC use it. A hub-only gateway endpoint therefore cannot serve the spokes. To centralize S3 in the hub, this lab uses an S3 **interface** endpoint (ENIs with private IPs, reachable over peering) plus the self-managed zone above.

| | Gateway endpoint | Interface endpoint |
|---|---|---|
| Mechanism | Route table prefix-list route | ENIs (PrivateLink) |
| Usable from peered VPCs | No | Yes |
| DNS | Public S3 names | Private DNS or your own PHZ |
| Cost | Free | Per AZ-hour + per GB |

## Stages

Each folder is its own Terraform root with local state. Later stages read `../02-vpc/terraform.tfstate` through `terraform_remote_state`.

| Folder | What it creates |
|---|---|
| [01-ami](01-ami/) | Packer AMI `ec-ubuntu-no-ssm-agent-*` (Ubuntu 24.04, SSM Agent snap removed) |
| [02-vpc](02-vpc/) | `hub`, `spoke1`, `spoke2` VPCs, 2 private subnets each (1a, 1c), one private route table each |
| [03-peering](03-peering/) | Peering hub↔spoke1 and hub↔spoke2, plus the routes in both directions |
| [04-endpoints](04-endpoints/) | Hub endpoint SG; interface endpoints `ssm`, `ssmmessages`, `ec2messages`, `s3`; 4 private hosted zones + S3 wildcard record |
| [05-compute](05-compute/) | IAM role/profile (`AmazonSSMManagedInstanceCore`), one SG per spoke (egress 443 to hub CIDR only), `spoke1-instance` (custom AMI + user data), `spoke2-instance` (stock Ubuntu) |

Address plan:

| VPC | CIDR | Subnets |
|---|---|---|
| hub | 10.0.0.0/16 | 10.0.1.0/24, 10.0.2.0/24 |
| spoke1 | 10.1.0.0/16 | 10.1.1.0/24, 10.1.2.0/24 |
| spoke2 | 10.2.0.0/16 | 10.2.1.0/24, 10.2.2.0/24 |

## Usage

See [runorder.md](runorder.md) for the exact commands, verification and cleanup.

## Prerequisites

- AWS CLI credentials for ap-northeast-1 (`aws sts get-caller-identity` works)
- Session Manager plugin on your laptop
- Terraform >= 1.12 (AWS provider >= 6.0), Packer
- IAM permissions for EC2, VPC, IAM, Route 53 and SSM

## Cost note

4 interface endpoints × 2 AZs are billed hourly, plus 4 hosted zones. Destroy when you finish the lab.
