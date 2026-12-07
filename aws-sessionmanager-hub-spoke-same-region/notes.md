# Lab notes: Hub & Spoke Session Manager (single region)

Region: `ap-northeast-1` (Tokyo)

## Goal

Private EC2 instances in two spoke VPCs, with no internet, no NAT, no SSH and no bastion, are managed through Session Manager. The SSM and S3 interface endpoints live **only in the hub VPC** and are reached over VPC peering.

## Result: working ✅

Both spoke instances registered with Systems Manager and show as **Online**:

| Spoke | Private IP | AMI | SSM Agent | Ping |
|---|---|---|---|---|
| spoke1 | 10.1.1.48 | custom, no agent (Packer) | 3.3.5828.0 (installed at boot from S3 through the hub endpoint) | Online |
| spoke2 | 10.2.1.170 | stock Ubuntu 24.04 | 3.3.4793.0 (preinstalled snap) | Online |

The spoke1 agent version is newer than spoke2's, which confirms that spoke1's agent came from the `latest` package in the regional SSM S3 bucket. That download had to pass through the hub's S3 interface endpoint, so S3 over peering plus the self-managed DNS works. See [Verification results](#verification-results) below for the commands and output.

## Resources created

**01-ami**: `ec-ubuntu-no-ssm-agent-<timestamp>`, Ubuntu 24.04 with the SSM Agent snap removed.

**02-vpc**: three VPCs with no IGW or NAT, each with 2 private subnets and one route table.

| VPC | CIDR | Subnets |
|---|---|---|
| hub | 10.0.0.0/16 | 10.0.1.0/24, 10.0.2.0/24 |
| spoke1 | 10.1.0.0/16 | 10.1.1.0/24, 10.1.2.0/24 |
| spoke2 | 10.2.0.0/16 | 10.2.1.0/24, 10.2.2.0/24 |

**03-peering**: hub↔spoke1 and hub↔spoke2, with routes both ways. The spokes are not peered with each other.

**04-endpoints**: interface endpoints `ssm`, `ssmmessages`, `ec2messages` and `s3` in the hub, with private DNS **off**. The endpoint SG allows 443 from all three CIDRs. One private hosted zone per service (plus a `*.s3` wildcard record) aliases the standard AWS hostname to the endpoint, and every zone is associated with all three VPCs.

**05-compute**: role `hubspoke-ssm-role` with `AmazonSSMManagedInstanceCore` and instance profile `hubspoke-ssm-profile`; one SG per spoke with no inbound rules and only outbound 443 to 10.0.0.0/16.

## Key concepts learned

- **Endpoint private DNS doesn't cross peering.** With `private_dns_enabled = true`, AWS's hidden hosted zone is attached only to the endpoint's own VPC. The fix is private DNS off, plus your own private hosted zone per service name (e.g. `ssm.ap-northeast-1.amazonaws.com`) with an alias to the endpoint, associated with **every** VPC.
- **Peering carries packets, not DNS.** Each VPC asks its own resolver (VPC CIDR +2), which only reads zones associated with that VPC. Without the association a spoke resolves public IPs, which it can't reach.
- **A gateway endpoint can't be shared.** An S3 gateway endpoint only serves traffic that starts in its own VPC. To centralize S3 in the hub, use an **interface** endpoint (ENIs reachable over peering).
- **The hub doesn't download anything.** The spoke instance is the client the whole way; the hub only holds the endpoint ENIs.
- **The SSM Agent needs 3 endpoints, for the life of the instance:** `ssm` (registration, Online status), `ec2messages` (commands) and `ssmmessages` (Session Manager shell). S3 is only a one-time install step for spoke1.
- **Session Manager never connects in.** The agent connects outward to the endpoints; your laptop connects to the same service, and the session meets in the middle.
- **Peering is not transitive.** spoke1 can't reach spoke2 through the hub.
- **Routes are needed both ways.** Spoke→hub routes carry the requests and hub→spoke routes carry the endpoints' replies.

## Verification results

All checks passed. Instance IDs and session IDs are replaced with placeholders.

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Both instances registered with SSM | Online | ✅ Online |
| 2 | Session Manager shell into spoke1 | `$` prompt | ✅ |
| 3 | `ssm.` hostname from spoke1 | hub IPs 10.0.x.x | ✅ 10.0.1.231, 10.0.2.124 |
| 4 | `s3.` hostname from spoke1 | hub IPs 10.0.x.x | ✅ 10.0.1.59, 10.0.2.210 |
| 5 | Agent installed at boot through the hub S3 endpoint | download + install OK | ✅ attempt 1, agent 3.3.5828.0 |
| 6 | Agent service | active (running) | ✅ |
| 7 | Internet from spoke1 | timeout | ✅ no internet |
| 8 | spoke1 → spoke2 | timeout | ✅ unreachable |

### 1. Instances Online (from the laptop)

```
$ aws ssm describe-instance-information --region ap-northeast-1 \
    --query "InstanceInformationList[].[InstanceId,PingStatus,PlatformName,IPAddress]" --output table
-----------------------------------------------------------
|               DescribeInstanceInformation               |
+----------------------+---------+---------+--------------+
|  <spoke2-instance-id> |  Online |  Ubuntu |  10.2.1.170  |
|  <spoke1-instance-id> |  Online |  Ubuntu |  10.1.1.48   |
+----------------------+---------+---------+--------------+
```

### 2. Session Manager into spoke1

```
$ aws ssm start-session --target <spoke1-instance-id> --region ap-northeast-1
Starting session with SessionId: <session-id>
$
```

No SSH, no bastion, no inbound rule: the agent connects out to the hub endpoints and the session runs over that.

### 3–4. DNS resolves the standard AWS names to the hub endpoint ENIs

```
$ getent hosts ssm.ap-northeast-1.amazonaws.com
10.0.2.124      ssm.ap-northeast-1.amazonaws.com
10.0.1.231      ssm.ap-northeast-1.amazonaws.com
$ getent hosts s3.ap-northeast-1.amazonaws.com
10.0.1.59       s3.ap-northeast-1.amazonaws.com
10.0.2.210      s3.ap-northeast-1.amazonaws.com
```

Each endpoint has one ENI per hub subnet (10.0.1.0/24 in 1a, 10.0.2.0/24 in 1c). The private hosted zones associated with spoke1 make this work.

### 5. User data log: agent downloaded from S3 through the hub

```
$ sudo cat /var/log/user-data.log
Mon Dec  7 02:37:55 UTC 2026: Starting SSM Agent installation ...
Mon Dec  7 02:37:55 UTC 2026: Testing internet connectivity (expected to fail)...
PING 8.8.8.8 (8.8.8.8) 56(84) bytes of data.
--- 8.8.8.8 ping statistics ---
3 packets transmitted, 0 received, 100% packet loss, time 2051ms
No internet connectivity
Mon Dec  7 02:37:59 UTC 2026: DNS check for the S3 endpoint (expect a 10.0.x.x hub address)...
10.0.2.210      s3.ap-northeast-1.amazonaws.com
10.0.1.59       s3.ap-northeast-1.amazonaws.com
Mon Dec  7 02:37:59 UTC 2026: Downloading SSM Agent from https://s3.ap-northeast-1.amazonaws.com/amazon-ssm-ap-northeast-1/latest/debian_amd64/amazon-ssm-agent.deb ...
Mon Dec  7 02:38:00 UTC 2026: Downloaded SSM Agent (attempt 1)
Mon Dec  7 02:38:00 UTC 2026: Installing SSM Agent...
Unpacking amazon-ssm-agent (3.3.5828.0-1) ...
Setting up amazon-ssm-agent (3.3.5828.0-1) ...
● amazon-ssm-agent.service - amazon-ssm-agent
     Active: active (running) since Mon 2026-12-07 02:38:03 UTC; 626ms ago
... INFO [EC2Identity] Registering EC2 instance with Systems Manager
... INFO [EC2Identity] EC2 registration was successful.
... INFO EC2RoleProvider Successfully connected with instance profile role credentials
... INFO [CredentialRefresher] Credentials ready
Mon Dec  7 02:38:04 UTC 2026: User data script completed
```

What this shows, in order:
- the ping to 8.8.8.8 fails, so there is no internet;
- `s3.` already resolves to the hub ENIs at boot;
- the agent `.deb` downloads on the first attempt through the hub S3 endpoint and peering;
- the agent registers with SSM through the hub `ssm` endpoint using the instance profile role.

The whole flow took about 9 seconds from boot script start to registration.

### 6. Agent service

```
$ systemctl status amazon-ssm-agent
● amazon-ssm-agent.service - amazon-ssm-agent
     Loaded: loaded (/usr/lib/systemd/system/amazon-ssm-agent.service; enabled; preset: enabled)
     Active: active (running) since Mon 2026-12-07 02:38:03 UTC; 1h 10min ago
     CGroup: /system.slice/amazon-ssm-agent.service
             ├─ /usr/bin/amazon-ssm-agent
             ├─ /usr/bin/ssm-agent-worker
             ├─ /usr/bin/ssm-session-worker <session-id>
             ...
```

`ssm-session-worker` is the process serving the current Session Manager shell.

### 7–8. Isolation

```
$ curl -m 5 https://example.com || echo "no internet (expected)"
curl: (28) Connection timed out after 5000 milliseconds
no internet (expected)
$ curl -m 5 https://10.2.1.170 || echo "spoke2 unreachable (expected)"
curl: (28) Connection timed out after 5002 milliseconds
spoke2 unreachable (expected)
```

- There's no IGW or NAT, so there's no internet.
- spoke1 can't reach spoke2 (10.2.1.170), because peering is not transitive. spoke1's route table has no 10.2.0.0/16 route, and spoke2's SG has no inbound rule.

### Notes on the output

- **`Failed to stop amazon-ssm-agent.service: Unit ... not loaded`** during install is harmless. The package tries to stop an old agent, but this AMI has none.
- **`Warning: journal has been rotated ... insufficient permissions`** is harmless too. The session runs as `ssm-user`, so use `sudo systemctl status` for the full journal.
- **`Cannot perform start session: ... write: broken pipe`** means the laptop's connection to the Session Manager service dropped (local network). Start the session again; nothing is wrong in AWS.
- **`Your session timed out due to inactivity`** is the Session Manager idle timeout (20 minutes by default).

## Cleanup (endpoints and hosted zones bill hourly)

```bash
for stage in 05-compute 04-endpoints 03-peering 02-vpc; do
  (cd "$stage" && terraform destroy) || break
done
# then deregister the Packer AMI and delete its snapshot (see runorder.md)
```
