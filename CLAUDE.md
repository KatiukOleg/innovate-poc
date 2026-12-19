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

### Required environment variables

Account-specific values come from variables prefixed with the uppercased environment (`DEV_` / `PROD_`), never from committed files:

| Variable | Used by |
| --- | --- |
| `<ENV>_AWS_ACCOUNT_ID` | every unit (state bucket name, `allowed_account_ids`) |
| `<ENV>_EKS_ACCESS_CIDRS` | `eks`; comma-separated, `0.0.0.0/0` and `::/0` are rejected |
| `<ENV>_EKS_ADMIN_ROLE_ARN` | `eks` |
| `<ENV>_EKS_DEVELOPER_ROLE_ARN` | `eks`; optional |
| `<ENV>_KARPENTER_AMI_ALIAS` | `karpenter-nodepools`; must be pinned as `al2023@vYYYYMMDD` |

## Architecture

- `terraform/envs/root.hcl` is included by every unit. It generates `backend.tf` (S3 with native lockfile, one bucket per account/region/environment) and `aws-provider.tf`, so modules must not declare a backend or an `aws` provider.
- `terraform/envs/<env>/env.hcl` holds all sizing and version differences between environments. The unit `terragrunt.hcl` files are the same in dev and prod: change both together, and put differences in `env.hcl`.
- A new setting has to be added in three places: `env.hcl`, the unit's `inputs`, and the module's `variables.tf`.

Units apply in this order, wired through `dependency` outputs:

`networking` → `eks` → `karpenter-iam` → `karpenter-controller` → `karpenter-nodepools`

- No `dependency` block has `mock_outputs`, so a unit cannot be planned until its upstream units are applied.
- `karpenter-controller` and `karpenter-nodepools` configure the helm/kubernetes providers with `aws eks get-token`, so they need the AWS CLI and network access to the cluster API. `kubernetes_manifest` needs this even at plan time, and needs the Karpenter CRDs installed.
- `controller_association_id` and `controller_release` are passed between units only to enforce ordering through preconditions.

Design decisions that span modules:

- Cluster access uses EKS access entries only (`authentication_mode = "API"`, no creator admin), so the admin role ARN is the only way in. The developer role is limited to the `demo` namespace, which `karpenter-nodepools` creates.
- Pods get AWS permissions through EKS Pod Identity, not IRSA. The VPC CNI and Karpenter controller each have their own role.
- Self-managed addons are disabled. Addon order matters: pod identity agent → VPC CNI → system node group → CoreDNS.
- The Karpenter controller runs on the managed `system` node group through the `node-role=system` label. Workloads run on the `amd64` and `arm64` NodePools, which are on-demand only.
- Karpenter finds subnets by the `karpenter.sh/discovery` tag set in `networking`, but gets its security group by ID from `eks`.
- CRDs are a separate `karpenter-crd` Helm release on the same `karpenter_version` as the controller, which sets `skip_crds`.

## Known breakages

The stack does not deploy yet. Remove entries as they are fixed:

- `networking` units use source `modules/network`, and `eks` units depend on `../network`; both directories are named `networking`.
- `modules/networking/outputs.tf` is empty, but `eks` needs `private_subnet_ids`.
- `modules/eks/outputs.tf` misspells `cluster_security_group_id` as `cluster_secutiry_group_id`.
- `eks` units do not pass the required `enabled_cluster_log_types` from `env.hcl`.
- `modules/eks`: the developer policy association uses the cluster name as `principal_arn`.
- `modules/eks`: the system node group uses `m6i.small` / `m7i.small`, which are not real instance sizes (both families start at `large`).
- `modules/karpenter-iam`: access entry type `EC2-LINUX` fails validation; it should be `EC2_LINUX`.
