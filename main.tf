# CS 454 Project 3: HTTP API + Redis on a private Docker network.

locals {
  # Every resource name starts with this prefix, e.g. cs454-project3-dev.
  name_prefix = "cs454-project3-${var.environment}"

  redis_port = 6379
  api_port   = 3000
}

# --- Network and storage ----------------------------------------------------

# User-defined bridge network. Docker's embedded DNS resolves container names
# on it, which is how the API finds Redis.
resource "docker_network" "app" {
  name   = "${local.name_prefix}-net"
  driver = "bridge"
}

# Named volume for Redis data. Its lifetime is independent of the containers,
# but it IS managed here, so `terraform destroy` deletes it and its data.
resource "docker_volume" "redis_data" {
  name = "${local.name_prefix}-redis-data"
}

# --- Images -----------------------------------------------------------------

resource "docker_image" "redis" {
  name = var.redis_image

  # Leave the pulled image in the local cache on destroy; other projects on
  # this machine may use the same tag.
  keep_locally = true
}

# Built beforehand with `docker build` (see README). Terraform only looks it
# up, so planning fails if the image has not been built yet.
data "docker_image" "api" {
  name = var.api_image
}

# --- Containers -------------------------------------------------------------

resource "docker_container" "redis" {
  name    = "${local.name_prefix}-redis"
  image   = docker_image.redis.image_id
  restart = "unless-stopped"

  # Append-only file: log each write to /data rather than relying only on
  # periodic snapshots.
  command = ["redis-server", "--appendonly", "yes"]

  networks_advanced {
    name = docker_network.app.name
  }

  volumes {
    volume_name    = docker_volume.redis_data.name
    container_path = "/data"
  }

  healthcheck {
    test     = ["CMD", "redis-cli", "ping"]
    interval = "2s"
    timeout  = "1s"
    retries  = 10
  }

  # Do not report this container as created until its healthcheck passes.
  wait         = true
  wait_timeout = 60

  # No ports block: Redis is never published to the host.
}

resource "docker_container" "api" {
  name    = "${local.name_prefix}-api"
  image   = data.docker_image.api.id
  restart = "unless-stopped"

  # Referencing the Redis container's name also makes Terraform create Redis
  # (and wait for it to be healthy) before the API.
  env = [
    "SERVICE_NAME=${local.name_prefix}-api",
    "REDIS_HOST=${docker_container.redis.name}",
    "REDIS_PORT=${local.redis_port}",
  ]

  networks_advanced {
    name = docker_network.app.name
  }

  ports {
    internal = local.api_port
    external = var.host_port
    ip       = "127.0.0.1" # loopback only
  }
}
