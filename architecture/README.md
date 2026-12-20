# Innovate Inc. cloud architecture

This document proposes the AWS infrastructure for Innovate Inc.'s web application: a React single-page app, a Python/Flask REST API and a PostgreSQL database.

The design starts small and cheap for a few hundred users a day. It can grow to millions of users by raising limits and adding components, not by rebuilding.

## Summary

| Area | Recommendation |
| --- | --- |
| Cloud | AWS, one region to start (`eu-central-1`) |
| Accounts | Six accounts, set up with AWS Control Tower |
| Network | One VPC per environment, three availability zones in production, no public servers or load balancers |
| Frontend | React files in a private S3 bucket, served by CloudFront |
| Backend | Flask containers on Amazon EKS, with Karpenter adding and removing nodes |
| Database | Aurora PostgreSQL Serverless v2, in two availability zones |
| Delivery | GitHub Actions builds and tests, Argo CD deploys |

### Assumptions to confirm

- Most users and their data are in the EU. If not, choose another region before building anything.
- Source code is hosted on GitHub.
- Losing a whole AWS region is rare enough that restoring within hours is acceptable at launch (see [section 4.3](#43-disaster-recovery)).

### Why AWS

Both AWS and Google Cloud can run this application well, and GKE is a strong managed Kubernetes service. We recommend AWS because the Terraform code in this repository already creates the network, EKS and Karpenter there. AWS also offers Graviton (arm64) and Spot capacity, which Karpenter can use to lower compute cost.

## High-level diagram

```mermaid
flowchart LR
    user([Users])
    dev([Developers])
    cf["CloudFront<br/>+ AWS WAF"]
    gh["GitHub<br/>code, CI, config"]

    subgraph shared["Shared Services account"]
        ecr["ECR<br/>container registry"]
    end

    subgraph prod["Production account"]
        s3[("S3<br/>React app")]
        subgraph vpc["VPC, 3 availability zones"]
            alb["Internal<br/>load balancer"]
            subgraph eks["EKS cluster"]
                api["Flask API pods<br/>on Karpenter nodes"]
                argo["Argo CD<br/>on system nodes"]
            end
            db[("Aurora PostgreSQL<br/>writer + reader")]
        end
    end

    subgraph logs["Log Archive account"]
        bak[("Backup copies<br/>and audit logs")]
    end

    user -->|HTTPS| cf
    cf -->|"web app"| s3
    cf -->|"/api/*"| alb
    alb --> api
    api --> db
    db -.->|"daily copy"| bak
    dev -->|push| gh
    gh -->|"push image"| ecr
    ecr -->|"pull image"| api
    gh -->|"config, pulled by Argo CD"| argo
    argo -->|deploys| api
```

**How a request flows:** the browser loads the React app from CloudFront. API calls go to the same domain under `/api/*`. CloudFront passes them through a private connection to the internal load balancer, which sends them to a Flask pod. Only the pods can reach the database.

Using one domain for the app and the API also avoids cross-origin (CORS) setup.

## 1. Cloud environment structure

We recommend **six AWS accounts**, managed together with AWS Organizations and AWS Control Tower.

```mermaid
flowchart TB
    mgmt["Management<br/>billing, organization, sign-in"]
    mgmt --> sec["Security"]
    mgmt --> infra["Infrastructure"]
    mgmt --> work["Workloads"]
    sec --> log["Log Archive"]
    sec --> audit["Audit"]
    infra --> ss["Shared Services"]
    work --> np["Non-production"]
    work --> p["Production"]
```

| Account | Purpose | Why it is separate |
| --- | --- | --- |
| Management | Billing, account creation, staff sign-in | The most powerful account, so it runs no applications |
| Log Archive | Audit logs from all accounts, locked backup copies | An attacker in production can't erase the evidence or the backups |
| Audit | Security alerts from all accounts (GuardDuty, Security Hub) | One place to watch security, with no access to application data |
| Shared Services | Container registry used by all environments | The image tested in staging is exactly the one that runs in production |
| Non-production | Development and staging | Mistakes and experiments can't affect customers |
| Production | Live application and customer data | Smallest group of people with access |

**Why this number?**

- **Isolation:** an AWS account is the strongest boundary AWS offers. Sensitive user data stays in one account that few people can reach.
- **Billing:** costs are split by account automatically, so you can see what production costs compared with development.
- **Management:** Control Tower sets up accounts with security rules already in place, which suits a team with limited cloud experience.

**Alternatives considered**

- **One or two accounts** are simpler, but development mistakes could reach customer data, and splitting a live account later is hard.
- **One account per team or service** adds work that a small company doesn't need yet. Add accounts when teams or compliance rules require them. The first likely candidate is a separate staging account.

**Access:** staff sign in through IAM Identity Center with multi-factor authentication and get temporary credentials. There are no long-lived access keys. Organization-wide policies block risky actions, such as turning off audit logs or using unapproved regions.

## 2. Network design

### 2.1 VPC layout

Each environment has its own VPC, and the VPCs are not connected to each other. Every availability zone has three types of subnet:

| Subnet | Size per zone | Contains | Internet access |
| --- | --- | --- | --- |
| Public | `/24` | NAT gateways only | In and out |
| Private application | `/20` | EKS nodes, pods, internal load balancer | Outbound only, through NAT |
| Private database | `/24` | Aurora | None |

The application subnets are large because every pod gets its own IP address.

```mermaid
flowchart LR
    users([Users])
    cf["CloudFront + WAF"]
    subgraph vpc["Production VPC 10.50.0.0/16 (one zone shown, repeated in three)"]
        subgraph app["Private application subnet"]
            alb["Internal ALB"]
            pods["EKS nodes<br/>and pods"]
            ep["VPC endpoints"]
        end
        subgraph data["Private database subnet"]
            db[("Aurora")]
        end
        subgraph pub["Public subnet"]
            nat["NAT gateway"]
        end
    end
    aws["S3, ECR,<br/>Secrets Manager"]
    net([Internet])

    users -->|HTTPS| cf
    cf -->|"VPC origin"| alb
    alb --> pods
    pods -->|"port 5432"| db
    pods --> ep
    ep --> aws
    pods -->|"outbound only"| nat
    nat --> net
```

| | Non-production | Production |
| --- | --- | --- |
| Address range | `10.40.0.0/16` | `10.50.0.0/16` |
| Availability zones | 2 | 3 |
| NAT gateways | 1, to save money | 1 per zone, so one zone failing doesn't cut off the others |

VPC endpoints keep traffic to AWS services off the public internet. The S3 endpoint is free and should be there from the start. Others have an hourly cost, so add them in production first.

### 2.2 Network security

Security is applied in layers, so one mistake doesn't expose user data.

| Layer | Protection |
| --- | --- |
| Edge | AWS WAF blocks common attacks and limits request rates. AWS Shield Standard covers common DDoS attacks at no extra cost |
| Entry point | The load balancer is internal. It accepts traffic only from CloudFront, through a CloudFront VPC origin |
| Servers | Nodes and databases have no public IP addresses |
| Between components | Security groups allow only the connections that are needed, such as API to database on port 5432 |
| Inside the cluster | Kubernetes network policies block all pod traffic by default, then allow what each service needs |
| Cluster API | Reachable only from trusted IP ranges, with access controlled by IAM roles |
| Data in transit | TLS from the user to CloudFront, on to the load balancer and pods, and to the database |
| Monitoring | VPC Flow Logs record connections, and GuardDuty raises alerts on suspicious activity |

**Protecting sensitive data**

- All storage is encrypted with AWS KMS: database, backups, disks, S3 and container images.
- Passwords and keys live in AWS Secrets Manager, never in code or container images.
- Each application gets only the AWS permissions it needs, through EKS Pod Identity.
- Personal data is kept out of application logs.

## 3. Compute platform

### 3.1 How we use Kubernetes

We use **Amazon EKS**, where AWS runs and patches the Kubernetes control plane. There is one cluster for non-production and one for production.

Kubernetes is more than this application needs on day one. It is worth it here because the company wants managed Kubernetes and expects fast growth. If that changes, Amazon ECS with Fargate is the simpler alternative.

**What runs where**

| Component | Runs on | Reason |
| --- | --- | --- |
| React app | S3 and CloudFront, not Kubernetes | It is only static files. This is cheaper, faster for users and needs no scaling |
| Flask API | EKS, in its own namespace | Needs scaling, safe rollouts and private database access |
| Background jobs, when needed | EKS, with an SQS queue | Keeps slow work, such as sending email, out of user requests |
| PostgreSQL | Aurora, not Kubernetes | AWS handles backups, failover and patching |

**How the API is kept available**

- At least three copies run in production, spread across availability zones.
- Health checks remove a broken pod from the load balancer.
- A disruption budget keeps enough copies running while nodes are replaced.
- Rolling updates start new pods before stopping old ones.

Terraform creates the load balancer. The AWS Load Balancer Controller then registers the API pods with it, so CloudFront's connection doesn't depend on anything created inside the cluster.

### 3.2 Nodes, scaling and resources

| Node group | Managed by | Capacity | Used for |
| --- | --- | --- | --- |
| `system` | EKS managed node group, fixed size | On-demand, x86 | Karpenter, CoreDNS and other cluster tools |
| `arm64` (Graviton) | Karpenter | Production: on-demand. Non-production: Spot, falls back to on-demand | Default for the API |
| `amd64` (x86) | Karpenter | Same as above | Software that doesn't support Graviton |

Karpenter can't create the node it runs on, so the small `system` group must exist first.

**Scaling happens at two levels:**

1. **More pods:** the Horizontal Pod Autoscaler adds API pods when average CPU use passes a target, such as 60%.
2. **More nodes:** when pods don't fit, Karpenter starts a suitable, low-cost node. When load drops, it moves pods together and removes spare nodes.

Each node pool has a CPU limit, so a bug or an attack can't create an unlimited bill.

**Resource allocation**

- Every container declares the CPU and memory it needs. A starting point for the API is 250m CPU and 512 MiB of memory, adjusted after load testing.
- Memory limits are always set. CPU limits are left off for the API, to avoid slowing requests during short peaks.
- Quotas per namespace stop one application from using the whole cluster.

**Spot in production:** start with on-demand only. Once the API has proven it handles node replacement well, run some copies on Spot to save money.

### 3.3 Containers and delivery

```mermaid
flowchart LR
    pr["Pull request"] --> ci["GitHub Actions:<br/>test, scan, build"]
    ci -->|"signed image"| ecr["ECR"]
    ci -->|"new image version"| cfg["Deployment config<br/>repository"]
    cfg --> argo1["Argo CD:<br/>non-production"]
    argo1 --> stg["Development,<br/>then staging"]
    stg -->|"tests pass,<br/>person approves"| argo2["Argo CD:<br/>production"]
    ecr -.-> stg
    ecr -.-> argo2
```

**Building images**

- One small image for the API: multi-stage Dockerfile, Gunicorn as the web server, non-root user, read-only file system.
- Built for both x86 and arm64, so it can run on either node type.
- Built once. The same image moves from development to production without being rebuilt.

**Registry**

- Amazon ECR in the Shared Services account. Other accounts can only pull from it.
- Image tags can't be overwritten, images are scanned for known vulnerabilities, and old images are deleted automatically.
- Images are signed, and clusters accept only signed images.

**Deployment**

1. A pull request runs tests, code checks and security scans.
2. After merging, GitHub Actions builds and pushes the image. It uses short-lived AWS credentials (OIDC), so no AWS keys are stored in GitHub.
3. The pipeline updates the image version in the deployment config repository.
4. Argo CD, running in each cluster, sees the change and applies it. The pipeline never needs access to the clusters.
5. Production needs an approved pull request. To roll back, revert that change.

**Database changes** run as a separate step before the new version starts. Each change must also work with the previous version of the code, so a rollback is always safe.

**Frontend:** the pipeline builds the React app, uploads it to S3 and clears the cached `index.html` in CloudFront. Other files have unique names, so they can be cached for a long time.

**Infrastructure:** Terraform changes follow the same path: a pull request shows the plan, and a person approves it before it is applied.

## 4. Database

### 4.1 Recommended service

We recommend **Amazon Aurora PostgreSQL with Serverless v2**.

| Option | Strengths | Weaknesses for Innovate Inc. |
| --- | --- | --- |
| **Aurora PostgreSQL Serverless v2** (recommended) | Capacity follows load in small steps, storage grows automatically, fast failover, the second copy also serves reads | Costs more than a fixed size when load is steady and high. Not every PostgreSQL extension is available |
| RDS for PostgreSQL, Multi-AZ | Standard PostgreSQL, predictable price | The instance size must be chosen and changed by hand. The standby can't serve reads |
| PostgreSQL on Kubernetes | Full control | The team would own backups, failover and upgrades. Too risky for sensitive data |

Aurora fits because traffic is low now and hard to predict later. It avoids a database migration during the growth phase, when that would be most disruptive. If load becomes steady, the same cluster can move to fixed-size instances.

**Choose RDS instead** if the lowest, most predictable bill matters more than automatic scaling. The application would not need to change, because both speak PostgreSQL.

**Security:** the database sits in subnets with no internet route and accepts connections only from the API. Storage is encrypted, TLS is required, and the password is rotated automatically by Secrets Manager. The API uses an account with limited rights, not the administrator account.

**Connections:** many API pods can open too many database connections. Keep connection pools small from the start, and add RDS Proxy when the number of pods grows.

### 4.2 Backups and high availability

| Protection | Setup |
| --- | --- |
| Storage | Aurora keeps copies of the data in several availability zones automatically |
| High availability | One writer and one reader in different zones. If the writer fails, the reader takes over, usually in under 60 seconds |
| Continuous backup | Restore to any moment in the last 35 days, usually up to the last 5 minutes |
| Daily backup copy | AWS Backup copies a snapshot to the Log Archive account and to a second region. Copies are locked so they can't be deleted early |
| Accidental deletion | Deletion protection is on in production |
| Testing | Restore a backup every three months and record how long it takes |

Keep the reader at failover priority 0 or 1, so it scales with the writer and is large enough to take over.

Non-production can use one instance, a shorter backup period and a minimum capacity of zero, so the database pauses when nobody uses it.

### 4.3 Disaster recovery

RPO is how much recent data could be lost. RTO is how long recovery takes. These are **proposed targets** for the business to confirm and for restore tests to prove.

| Failure | Recovery | RPO | RTO |
| --- | --- | --- | --- |
| Pod or node | Kubernetes and Karpenter replace it | None | Minutes, with other copies still serving |
| Availability zone | Other zones continue, Aurora fails over | None | About 1 minute |
| Data deleted or corrupted by mistake | Restore to just before the mistake | 5 minutes | 2 hours |
| Production account compromised | Restore from the locked copy in another account | 24 hours | 1 day |
| Whole region | Rebuild with Terraform and Argo CD in `eu-west-1`, restore the copy | 24 hours | 8 hours |

When the business can't accept losing a day of data in a regional failure, add **Aurora Global Database**. It keeps a second region up to date, typically within a second, but costs noticeably more. More frequent backup copies are a cheaper middle step.

## 5. Monitoring

- **Metrics and alerts:** Amazon Managed Prometheus and Grafana. Alert on what users notice: error rate, response time and availability.
- **Logs:** application and cluster logs go to CloudWatch. Audit logs go to the Log Archive account.
- **Tracing:** OpenTelemetry in the Flask API shows where slow requests spend their time.
- **Cost:** AWS Budgets and Cost Anomaly Detection send alerts for every account.

## 6. Growing over time

Add components when measurements show a need, not in advance.

| Stage | Sign that it's time | What to add |
| --- | --- | --- |
| Launch: hundreds of users a day | | The design above, with small minimum sizes |
| Growth: tens of thousands | Slow database reads, slow requests | Redis cache (ElastiCache), background jobs with SQS, RDS Proxy, reads from the Aurora reader |
| Scale: millions | High steady load, stricter uptime needs | More readers, fixed-size database instances, part of the API on Spot, gradual (canary) releases, Savings Plans |
| Several regions | Users far away, or a day of data loss is unacceptable | Aurora Global Database and a second cluster |

**Main costs at launch** are the fixed ones: EKS control planes, NAT gateways, the minimum database capacity and the system nodes. To reduce them, use one NAT gateway in non-production, let the non-production database pause, and use Graviton and Spot. Price the chosen sizes in the AWS Pricing Calculator before starting.

## 7. What this repository already covers

The Terraform code is a proof of concept for the network and compute parts of this design.

| Part | Status |
| --- | --- |
| VPC, public and private application subnets, NAT gateways | In code |
| EKS, encrypted system nodes, Karpenter, x86 and Graviton node pools | In code |
| Spot in development with interruption handling | In code |
| Cluster access by IAM role, Pod Identity | In code |
| Database subnets and Aurora | To do |
| CloudFront, WAF, S3 frontend, internal load balancer | To do |
| VPC endpoints, flow logs, network policies, namespace quotas | To do |
| AWS accounts, ECR, GitHub Actions pipeline, Argo CD | To do |
| Backups, monitoring and alerts | To do |

**Suggested order:** accounts and sign-in, network and EKS, database and backups, delivery pipeline, edge (CloudFront and WAF), then monitoring. Run a load test and a restore test before launch.

The [Terraform guide](../terraform/README.md) explains how to deploy the existing code.
