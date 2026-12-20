# Cloud infrastructure Design

This repository has two parts: the architecture design for Innovate Inc.'s web application on AWS, and Terraform code that builds the network and Kubernetes part of it.

| Folder | What it contains | Read it to |
| --- | --- | --- |
| [`architecture/`](architecture/README.md) | Design document with diagrams: AWS accounts, network, Kubernetes, delivery pipeline and database | Understand the full design and the reasons behind it |
| [`terraform/`](terraform/README.md) | Terraform modules and Terragrunt units for a VPC and an EKS cluster with Karpenter, for `dev` and `prod` | Deploy the cluster, or run a workload on x86 or Graviton |

## How they relate

The design covers the whole platform. The Terraform code is a proof of concept for its core:

- **In code:** the VPC, the EKS cluster, and Karpenter node pools for x86 and Graviton (arm64). Spot Instances are used in `dev`.
- **Design only:** the AWS account structure, database, frontend hosting, delivery pipeline, backups and monitoring.

The design document has the [full status list](architecture/README.md#7-what-this-repository-already-covers).

## Where to start

- **Reviewing the design:** [high-level diagram](architecture/README.md#high-level-diagram)
- **Deploying the cluster:** [deployment steps](terraform/README.md#deploy-the-cluster)
- **Running an application as a developer:** [x86 and Graviton example](terraform/README.md#run-a-workload-on-x86-or-graviton)
