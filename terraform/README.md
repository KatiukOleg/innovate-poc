# EKS with Karpenter, Graviton and Spot

Terraform modules and Terragrunt units that create an EKS cluster on AWS (`eu-central-1`) and let [Karpenter](https://karpenter.sh) add nodes on demand.

| | dev | prod |
| --- | --- | --- |
| x86 (`amd64`) and Graviton (`arm64`) node pools | yes | yes |
| Capacity | Spot, falls back to on-demand | on-demand only |
| Availability zones | 2 | 3 |
| Deletion protection | off | on |

```text
modules/        Terraform modules
envs/
  root.hcl      S3 state and AWS provider, shared by all units
  <env>/env.hcl Sizes, versions and feature flags per environment
  <env>/<unit>  One Terragrunt unit per module
```

Paths in this guide are relative to this `terraform/` folder.

## Deploy the cluster

You need Terraform 1.10 or newer, Terragrunt 1.x, AWS CLI v2 and `kubectl`.

**1. Sign in to AWS with the admin role.** Use the same role as in `DEV_EKS_ADMIN_ROLE_ARN` below: no other identity gets admin access to the cluster. It also needs permission to create the AWS resources.

**2. Set the account values.** Use the `PROD_` prefix for prod.

```bash
export DEV_AWS_ACCOUNT_ID="111122223333"
export DEV_EKS_ADMIN_ROLE_ARN="arn:aws:iam::111122223333:role/eks-admin"
export DEV_EKS_DEVELOPER_ROLE_ARN="arn:aws:iam::111122223333:role/eks-developer" # optional
export DEV_EKS_ACCESS_CIDRS="<your-public-ip>/32" # public IPs allowed to reach the cluster API; find yours with: curl -s https://checkip.amazonaws.com
export DEV_KARPENTER_AMI_ALIAS="al2023@vYYYYMMDD" # pinned node image version
```

To find the latest image version:

```bash
aws ssm get-parameter --region eu-central-1 --query Parameter.Value --output text \
  --name /aws/service/eks/optimized-ami/1.37/amazon-linux-2023/x86_64/standard/recommended/image_id |
  xargs aws ec2 describe-images --region eu-central-1 --query 'Images[0].Name' --output text --image-ids
```

The name ends in `vYYYYMMDD`.

**3. Check the Spot role (dev).** Terraform creates the account-wide Spot service-linked role. If `aws iam get-role --role-name AWSServiceRoleForEC2Spot` finds it already, set `create_spot_service_linked_role = false` in `envs/dev/env.hcl`.

**4. Apply the units in order.** Each command shows its plan and asks for approval. Wait for one to finish before running the next.

Start with the network. `--backend-bootstrap` creates the state bucket, so only this first command needs it:

```bash
cd envs/dev/networking
terragrunt run --backend-bootstrap -- apply
```

EKS cluster and system nodes:

```bash
cd ../eks
terragrunt apply
```

IAM roles, interruption queue and Spot role for Karpenter:

```bash
cd ../karpenter-bootstrap
terragrunt apply
```

Karpenter controller:

```bash
cd ../karpenter-controller
terragrunt apply
```

x86 and Graviton node pools:

```bash
cd ../karpenter-nodepools
terragrunt apply
```

**5. Check the result.**

```bash
aws eks update-kubeconfig --region eu-central-1 --name eks-karpenter-dev
kubectl get nodepools   # amd64 and arm64 should be ready
```

To remove dev, delete the workloads, then run `terragrunt run --all --no-auto-approve -- destroy` in `envs/dev`. In prod, `deletion_protection` blocks this.

## Run a workload on x86 or Graviton

For developers. You need credentials for the developer role, which must be allowed to call `eks:DescribeCluster`, and an IP address in the allowed list. You can deploy to the `demo` namespace.

```bash
aws eks update-kubeconfig --region eu-central-1 --name eks-karpenter-dev
```

Choose the processor with `nodeSelector`:

| Run on | `karpenter.sh/nodepool` |
| --- | --- |
| x86 (Intel or AMD) | `amd64` |
| Graviton | `arm64` |

```bash
ARCH=arm64 # or amd64

kubectl apply -f - <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-${ARCH}
  namespace: demo
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-${ARCH}
  template:
    metadata:
      labels:
        app: web-${ARCH}
    spec:
      nodeSelector:
        karpenter.sh/nodepool: ${ARCH}
      containers:
        - name: web
          image: public.ecr.aws/nginx/nginx:1.29
          resources:
            requests:
              cpu: 250m
              memory: 128Mi
            limits:
              memory: 128Mi
YAML
```

If no node has room, the pod stays `Pending` while Karpenter starts one. Then check the processor:

```bash
kubectl -n demo rollout status deployment/web-${ARCH} --timeout=5m
kubectl -n demo exec deployment/web-${ARCH} -- uname -m   # aarch64 = Graviton, x86_64 = x86
```

Clean up, and Karpenter removes the empty node:

```bash
kubectl -n demo delete deployment web-${ARCH}
```

Good to know:

- **Your image must support the processor you choose.** Otherwise the container fails with `exec format error` or the image can't be pulled. Build for both with `docker buildx build --platform linux/amd64,linux/arm64`.
- **Always set a `nodeSelector`.** Without one, a pod can land on either processor type, or on the x86 system nodes.
- **Dev uses Spot.** AWS can take a node back with two minutes' notice. For work that can't be interrupted, add `karpenter.sh/capacity-type: on-demand` to the `nodeSelector`.
- **Set CPU and memory requests.** Karpenter uses them to choose the node size.

## Update provider versions

Each unit has a committed `.terraform.lock.hcl` that pins the exact provider versions and their checksums. `terragrunt init` uses it automatically, so day-to-day work needs nothing extra.

Regenerate the lock files when you:

- upgrade providers to newer versions
- change a version constraint in a module's `versions.tf`
- add a module, or add a provider to a module
- need another platform, such as `-platform=windows_amd64`

Otherwise `terragrunt init` fails because the lock file no longer matches the configuration.

Run this from the `terraform/` folder. It needs no AWS access, but takes several minutes because it downloads each provider for every platform:

```bash
for module in networking eks karpenter-bootstrap karpenter-controller karpenter-nodepools; do
  (
    cd "modules/$module"
    rm -f .terraform.lock.hcl   # start fresh so the newest allowed versions are chosen
    terraform providers lock \
      -platform=darwin_arm64 -platform=darwin_amd64 \
      -platform=linux_amd64 -platform=linux_arm64
    for env in dev prod; do
      cp .terraform.lock.hcl "../../envs/$env/$module/.terraform.lock.hcl"
    done
    rm .terraform.lock.hcl      # the units hold the committed copies
  )
done
```

To update one module only, change the list after `for module in`. Review the new versions with `git diff`, then commit the lock files.
