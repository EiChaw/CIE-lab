# fake-service-packer

Packer templates that bake [nicholasjackson/fake-service](https://github.com/nicholasjackson/fake-service)
into three Ubuntu 24.04 AMIs, one per service, with a ready-to-run systemd unit.
Instances launched from these AMIs start the service on boot. No user_data or manual setup is needed.

The AMIs feed a Terraform project that runs a three-tier service chain across VPC peering:

```
customer-profile (Singapore) ──▶ account (Tokyo) ──▶ statement (Tokyo)
        :9095                        :9091               :9093
```

| AMI | Region | App port (ALB target) | Upstream |
|---|---|---|---|
| customer-profile | ap-southeast-1 | 9095 | `http://account.internal.dashboardhcloud.click` |
| account | ap-northeast-1 | 9091 | `http://statement.internal.dashboardhcloud.click` |
| statement | ap-northeast-1 | 9093 | none |

Each AMI is built directly in the region where it runs, with no cross-region copy.
Upstream URLs have no port: each internal ALB listens on **port 80** and forwards to the app port.

## What's baked into each AMI

- `/usr/local/bin/fake-service` (v0.26.2 release binary)
- `/etc/fake-service/fake-service.env` with per-service `NAME`, `MESSAGE`, `LISTEN_ADDR`, `UPSTREAM_URIS`
- `/etc/systemd/system/fake-service.service`: enabled, `Restart=always`, runs as a non-root `fake-service` user, basic hardening
- Amazon SSM agent (shipped with Ubuntu, verified during the build)
- IMDSv2 required

The build fails if the SSM agent is missing or disabled, or if fake-service doesn't answer `/health`.

## Layout

```
fake_service_images.pkr.hcl      source + 3 builds (one per service), manifest post-processor
variables.pkr.hcl                services map (region, name, port, upstream), version, tags
variables.pkrvars.hcl            local overrides (owner prefix)
files/fake-service.service       systemd unit (same for all services)
scripts/install-fake-service.sh  install, configure, enable, smoke test, clean up
```

## Build

Prerequisites: Packer >= 1.10, AWS credentials, and a default VPC in each build region
(the temporary build instance needs a public IP).

```bash
packer init .
packer validate -var-file="variables.pkrvars.hcl" .

# all 3 AMIs (built in parallel)
packer build -var-file="variables.pkrvars.hcl" -only='fake-service.*' .

# just one
packer build -var-file="variables.pkrvars.hcl" -only='fake-service.amazon-ebs.account' .
```

If your AWS CLI signs in with `aws login`, Packer can't read that session directly. Export it first:

```bash
eval "$(aws configure export-credentials --format env)"
```

AMI IDs are written to `manifest.json` (git-ignored).

## Use the AMIs in Terraform

```hcl
data "aws_ami" "account" {
  provider    = aws.tokyo
  owners      = ["self"]
  most_recent = true

  filter {
    name   = "tag:Service"
    values = ["account"]
  }
}
```

## Verify an instance

```bash
systemctl status fake-service
cat /etc/fake-service/fake-service.env
curl localhost:9093/health        # OK
curl localhost:9093/              # JSON response from the service
journalctl -u fake-service -f
```
