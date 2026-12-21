# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Terragrunt/Terraform PoC for an EKS cluster with Karpenter on AWS (`eu-central-1`), with `dev` and `prod` environments. There is no CI and there are no automated tests; the checks below are the only verification.

## Commands

```bash
# Formatting (Terraform and Terragrunt files are formatted by different tools)
terraform fmt -check -recursive terraform
cd terraform/envs && terragrunt hcl fmt --check

# Validate one module, no AWS access needed
cd terraform/modules/<module> && terraform init -backend=false && terraform validate

# Validate Terragrunt config, and show unit order (from terraform/envs/<env>; needs the env vars below)
terragrunt hcl validate
terragrunt hcl validate --inputs    # compares unit inputs with module variables
terragrunt list --dag --tree

# Plan one unit (needs AWS credentials for that account)
cd terraform/envs/<env>/<unit> && terragrunt plan
```

- `terragrunt run --all apply` adds `-auto-approve` by default; pass `--no-auto-approve` to keep the prompt.
- The state bucket is only created when `--backend-bootstrap` is passed.
- Spot needs the EC2 Spot service-linked role, which is shared by the whole AWS account. `create_spot_service_linked_role` in `env.hcl` creates it in `karpenter-bootstrap` (on in dev, off in prod). Creation fails if the role already exists, so enable it for only one environment per account, and set it to `false` or import the role if the account already has it.

### Required environment variables

Account-specific values come from variables prefixed with the uppercased environment (`DEV_` / `PROD_`), never from committed files:

| Variable | Used by |
| --- | --- |
| `<ENV>_AWS_ACCOUNT_ID` | every unit (state bucket name, `allowed_account_ids`) |
| `<ENV>_EKS_ACCESS_CIDRS` | `eks`; comma-separated IPv4 CIDRs, `/16` or narrower; must not be empty |
| `<ENV>_EKS_ADMIN_ROLE_ARN` | `eks`; IAM role ARN (`arn:aws:iam::...:role/...`), not the `sts` assumed-role ARN |
| `<ENV>_EKS_DEVELOPER_ROLE_ARN` | `eks`; optional |
| `<ENV>_KARPENTER_AMI_ALIAS` | `karpenter-nodepools`; must be pinned as `al2023@vYYYYMMDD` |

## Architecture

- `terraform/envs/root.hcl` is included by every unit. It generates `backend.tf` (S3 with native lockfile, one bucket per account/region/environment) and `aws-provider.tf`, so modules must not declare a backend or an `aws` provider.
- `terraform/envs/<env>/env.hcl` holds all sizing and version differences between environments. The unit `terragrunt.hcl` files are the same in dev and prod: change both together, and put differences in `env.hcl`.
- `deletion_protection` in `env.hcl` (on in prod, off in dev) sets EKS deletion protection and, through `root.hcl`, Terragrunt `prevent_destroy` on every unit.
- A new setting has to be added in three places: `env.hcl`, the unit's `inputs`, and the module's `variables.tf`.

Units apply in this order, wired through `dependency` outputs:

`networking` → `eks` → `karpenter-bootstrap` → `karpenter-controller` → `karpenter-nodepools`

- Every `dependency` block has `mock_outputs`, allowed only for `validate` and `plan` (merge strategy `shallow`), so `run --all plan` works before upstream units are applied, and `apply` still needs real outputs. Plans that use mocks show placeholder values (IDs, ARNs, endpoint) for anything that comes from an unapplied unit.
- Mocks don't help `karpenter-nodepools` on a new account: `kubernetes_manifest` needs a real cluster with the CRDs at plan time (see below). The helm provider in `karpenter-controller` points at a mock endpoint, so expect that plan to be unreliable too. Leave them out with `--filter '!name=karpenter-controller' --filter '!name=karpenter-nodepools'`.
- `karpenter-controller` and `karpenter-nodepools` configure the helm/kubernetes providers with `aws eks get-token`, so they need the AWS CLI and network access to the cluster API. `kubernetes_manifest` needs this even at plan time, and needs the Karpenter CRDs installed.
- Run those two units with credentials for the role in `<ENV>_EKS_ADMIN_ROLE_ARN`. The role that creates the cluster gets no Kubernetes access by default, so any other identity is rejected by the cluster API, even at plan time. Check with `aws sts get-caller-identity`.
- `controller_association_id` and `controller_release` are passed between units only to enforce ordering through preconditions.

Design decisions that span modules:

- Cluster access uses EKS access entries only (`authentication_mode = "API"`, no creator admin), so the admin role ARN is the only way in. The developer role is limited to the `demo` namespace, which `karpenter-nodepools` creates.
- Pods get AWS permissions through EKS Pod Identity, not IRSA. The VPC CNI and Karpenter controller each have their own role.
- Self-managed addons are disabled. Addon order matters: pod identity agent → VPC CNI → system node group → CoreDNS.
- The Karpenter controller runs on the managed `system` node group through the `node-role=system` label. Workloads run on the `amd64` and `arm64` NodePools. `nodepool_capacity_types` in `env.hcl` sets their capacity: spot with on-demand fallback in dev, on-demand only in prod.
- Karpenter interruption handling uses an SQS queue and EventBridge rules in `karpenter-bootstrap`. AWS Health, spot interruption and instance state-change events are routed in both environments. Rebalance recommendations are not, because Karpenter does not drain nodes for them.
- Karpenter finds subnets by the `karpenter.sh/discovery` tag set in `networking`, but gets its security group by ID from `eks`.
- CRDs are a separate `karpenter-crd` Helm release on the same `karpenter_version` as the controller, which sets `skip_crds`.

