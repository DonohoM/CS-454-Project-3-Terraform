# CS 454 Project 3: Reproducible Infrastructure with Terraform

Terraform configuration that runs the Exercise 03 HTTP API and Redis on a local Docker host. No cloud account is used. The application in `app/` is unchanged from the starter package.

Contents: [Architecture](#architecture) · [Prerequisites](#prerequisites) · [Setup](#setup) · [Controlled change](#controlled-change-part-b) · [State and persistence](#state-persistence-and-lifecycle-part-c) · [Teardown](#teardown) · [Explanation](#engineering-explanation-part-d) · [Evidence](#evidence-part-e) · [Sources](#sources-and-assistance)

## Architecture

```mermaid
flowchart LR
  client["curl / browser"] -->|"127.0.0.1:host_port"| api
  subgraph net["Docker network: cs454-project3-ENV-net"]
    api["API container<br/>cs454-project3-ENV-api<br/>port 3000"] -->|"cs454-project3-ENV-redis:6379"| redis["Redis container<br/>cs454-project3-ENV-redis<br/>no host port"]
  end
  redis --> vol[("Volume<br/>cs454-project3-ENV-redis-data<br/>mounted at /data")]
```

`ENV` is the `environment` variable (`dev` by default). Only the API publishes a host port, bound to loopback.

| Path | Contents |
|---|---|
| `main.tf` | Network, volume, images, and containers |
| `variables.tf`, `outputs.tf`, `versions.tf` | Inputs, outputs, version constraints |
| `terraform.tfvars.example` | Documented example inputs |
| `app/` | Unchanged Exercise 03 application and Dockerfile |
| `evidence/` | Terminal transcripts |

| Variable | Default | Effect of changing it |
|---|---|---|
| `host_port` | `8080` | Replaces the API container |
| `environment` | `dev` | Renames, and so replaces, the whole stack **including the Redis volume** |
| `api_image` | `cs454-project3-api:1.0` | Replaces the API container |
| `redis_image` | `redis:7-alpine` | Replaces the Redis container; the volume stays |

## Prerequisites

| Tool | Version used | Required |
|---|---|---|
| Terraform CLI | 1.17.2 | 1.5.0 or newer |
| Docker provider (`kreuzwerker/docker`) | 4.6.0 | exactly 4.6.0, pinned; installed by `terraform init` |
| Docker Desktop / Engine | 29.8.0 | running, usable without `sudo` |
| `curl` | macOS 27.0.1 built-in | any |

Internet access is needed for the first provider and image download. Host port 8080 must be free (and 8081 for the controlled change).

If Terraform cannot connect to Docker (for example, `/var/run/docker.sock` does not exist), point it at the active Docker context:

```bash
export DOCKER_HOST="$(docker context inspect --format '{{.Endpoints.docker.Host}}')"
```

## Setup

From the repository root:

```bash
# 1. Build the API image. Terraform looks this up but does not build it.
docker build -t cs454-project3-api:1.0 ./app

# 2. Choose settings.
cp terraform.tfvars.example terraform.tfvars

# 3. Provision.
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply

# 4. Test.
terraform output
curl http://localhost:8080
curl http://localhost:8080
```

Each response is JSON with `redisError` set to `null` and a `redisCount` that increases by one.

**Startup order.** The API container's settings reference the Redis container's name, so Terraform creates Redis first. Redis has a health check and `wait = true`, so Terraform does not continue until `redis-cli ping` succeeds. This ordering applies only during `apply`. If Docker later restarts the containers, the API may start first. The API opens a new Redis connection per request and does not retry: until Redis is ready it returns HTTP 200 with a non-null `redisError`, and the next request tries again.

## Controlled change (Part B)

Starting from the applied configuration, set `host_port = 8081` in `terraform.tfvars`, then:

```bash
terraform plan -out=change.tfplan
terraform show -no-color change.tfplan > change-plan.txt   # readable copy
terraform apply change.tfplan
terraform output -raw api_url
curl http://localhost:8081
```

Result: `1 added, 0 changed, 1 destroyed`. Terraform **replaced** the API container, because the published port is fixed when a container is created; the plan marks `external = 8080 -> 8081 # forces replacement`. The network, volume, image, and Redis container do not depend on `host_port`, so they were untouched. `redisCount` continued from 2 to 3 while `localCount`, held in the API process's memory, restarted at 1.

## State, persistence, and lifecycle (Part C)

### What Terraform owns

| `terraform state list` | Object |
|---|---|
| `docker_network.app` | Private network |
| `docker_container.api` | API container |
| `docker_container.redis` | Redis container |
| `docker_volume.redis_data` | Redis data volume |
| `docker_image.redis` | Redis image reference |
| `data.docker_image.api` | Read-only lookup of the prebuilt API image; **not** owned |

### API replacement

```bash
terraform apply -replace=docker_container.api
```

The API container ID changed. The Redis container ID and volume did not. `localCount` restarted at 1 and `redisCount` went from 6 to 7, so the count is stored in Redis rather than in the API.

### Redis durability

The test above does not show durability, because the Redis process never stopped: the count could have been only in its memory. The additional test is to replace the Redis container while keeping the volume, then check that the count continues:

```bash
terraform apply -replace=docker_container.redis
```

I also ran this: the Redis container ID changed, the volume stayed, and `redisCount` went from 9 to 10. This was a graceful stop. A crash test (`docker kill`, or power loss) would be stricter: Redis's append-only file is flushed to disk once per second by default, so up to about a second of writes could be lost.

### Configuration and state

**Configuration** (`.tf` and variable files) describes what should exist. **State** (`terraform.tfstate`) records which real objects Terraform created, mapping each resource address to a real ID along with its last known attributes. `plan` refreshes state from Docker and compares the result with the configuration. Without state, Terraform would not know that the running containers are its own and would try to create them again, failing on name conflicts.

### Manual changes outside Terraform

Terraform notices at the next `plan`, not at the moment of the change. I removed the API container with `docker rm -f`. `terraform state list` still showed it, since nothing had refreshed state; `plan` then proposed `1 to add`, and `apply` recreated it. Terraform sees only objects it manages and attributes the provider reads. An extra container started by hand would not appear in a plan.

## Teardown

```bash
terraform destroy
terraform state list                            # empty
docker ps -a --filter name=cs454-project3       # empty
docker network ls --filter name=cs454-project3  # empty
docker volume ls --filter name=cs454-project3   # empty
```

Use the same workspace and variable file as for `apply`.

- **Volume:** destroyed along with its data, because Terraform manages it. The next `apply` starts counting from 1. Back up the volume first if the data matters.
- **Redis image:** stays in the local cache (`keep_locally = true`), since other projects may use it.
- **API image:** stays, since Terraform does not own it. Remove it with `docker rmi cs454-project3-api:1.0`.

## Engineering explanation (Part D)

### Terraform and Docker Compose

| | Docker Compose | Terraform |
|---|---|---|
| Scope | Containers, networks, and volumes on Docker | Any platform with a provider |
| Tracking | Labels on Docker objects | Separate state file |
| Reviewing a change | `--dry-run` previews actions | `plan` shows attribute-level changes and can be saved and applied exactly |
| Unchanged services | Left alone by `up` | Left alone by `apply` |
| Drift | Mainly notices configuration changes and missing containers | Compares refreshed attributes with the configuration |
| Data volumes | Kept by `down` unless `-v` is given | Deleted by `destroy` |
| Developer features | Builds images, aggregates logs, watches files | Not its purpose |

For one developer running these two containers, Compose is simpler. Terraform is worth its state-management cost when changes need review or when the infrastructure extends beyond one Docker host.

### Cloud concepts

| Here | Concept | AWS | Azure |
|---|---|---|---|
| API container | Container workload | ECS on Fargate | Azure Container Apps |
| Docker network, no Redis host port | Network/subnet isolation | VPC private subnets and security groups | Virtual Network subnets and network security groups |
| Redis container and volume | Persistent storage | EFS mounted in a Redis task, or ElastiCache as a managed datastore | Azure Files mounted in a Redis container, or Azure Managed Redis |
| `127.0.0.1:host_port` | External endpoint | Application Load Balancer | Container Apps ingress |

The mapping is not exact. A Docker network and volume exist on one host, while the cloud versions span machines and add access control. A load balancer also adds TLS, health checks, and multiple targets. In the cloud, the API image would come from a registry (ECR or ACR) instead of a local build.

## Evidence (Part E)

[`evidence/`](evidence/) holds transcripts of one continuous session with the submitted code. Each shows the command, its output, and its exit code. `-auto-approve` was used only to record without prompts; review the plan when running this interactively.

| File | Shows |
|---|---|
| [01](evidence/01-versions-and-build.txt) | Tool versions, API image build |
| [02](evidence/02-init-fmt-validate-plan.txt) | `init`, `fmt`, `validate`, `plan` |
| [03](evidence/03-apply-and-http.txt) | `apply`, HTTP tests, Redis not published, clean second plan |
| [04](evidence/04-state-list.txt) | `state list`, network members, volume |
| [05](evidence/05-controlled-change.txt), [plan](evidence/05-controlled-change-plan.txt) | `host_port` change |
| [06](evidence/06-persistence-api-replacement.txt) | Count survives API replacement |
| [07](evidence/07-durability-redis-replacement.txt) | Count survives Redis container replacement |
| [08](evidence/08-manual-change.txt) | Container removed outside Terraform, then repaired |
| [09](evidence/09-destroy.txt) | `destroy` and verification |

Three commands fail on purpose: connecting to Redis from the host (03) and connecting to the old or destroyed endpoint (05, 09).

## Sources and assistance

- [Exercise 03: Compose services](https://github.com/UAH-Computer-Science/cs454-Course-Exercises/tree/main/exercise-03-compose-services): application source
- [Exercise 06: Terraform IaC](https://github.com/UAH-Computer-Science/cs454-Course-Exercises/tree/main/exercise-06-terraform-iac): Terraform patterns
- [Terraform CLI documentation](https://developer.hashicorp.com/terraform/cli) and [Docker provider documentation](https://registry.terraform.io/providers/kreuzwerker/docker/latest/docs)
- [Claude Code](https://claude.com/product/claude-code): README assistance
