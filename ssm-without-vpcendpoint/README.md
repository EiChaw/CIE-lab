# AWS SSM Session Manager without VPC Endpoints (via NAT Gateway)

Connect to **private EC2 instances** with AWS Systems Manager Session Manager. No SSH keys, no bastion host and no inbound ports are needed.
The SSM Agent reaches the **public SSM endpoints through a NAT Gateway**, so this lab uses **no VPC interface endpoints**.

- Region: `ap-northeast-1` (Tokyo)
- Terraform `>= 1.12`, AWS provider `>= 6.0.0`

## Architecture

![Architecture](./architecture.png)

🖼️ Editable diagram: [architecture.excalidraw](./architecture.excalidraw) (open at https://excalidraw.com or with the VS Code Excalidraw extension)

```
EC2 (private subnet) ──▶ NAT Gateway ──▶ Internet Gateway ──▶ AWS SSM public endpoints ◀── Laptop (AWS CLI + Session Manager plugin)
```

| Component | Detail |
|---|---|
| VPC | `10.0.0.0/16` |
| Public subnets | `10.0.1.0/24`, `10.0.2.0/24`, `10.0.3.0/24` (IGW + NAT Gateway) |
| Private subnets | `10.0.253.0/24`, `10.0.254.0/24`, `10.0.255.0/24` (`0.0.0.0/0` → NAT) |
| EC2 | 2 × Ubuntu 24.04 `t2.micro` (SSM Agent pre-installed) |
| IAM | Instance profile with `AmazonSSMManagedInstanceCore` |
| Security group | No inbound rules, outbound to `0.0.0.0/0` |

## Prerequisites

- AWS CLI configured
- [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/install-plugin-macos-overview.html) installed

## Quick start

```bash
terraform init
terraform apply

terraform output session_manager_commands
aws ssm start-session --target <instance-id>
```

## Clean up

```bash
terraform destroy
```

> The NAT Gateway and Elastic IP are billed every hour, so destroy them after the lab.

## Lab notes

📘 Full lab notes (deployed resources, Terraform outputs, session output and verification results): **[note.md](./note.md)**
