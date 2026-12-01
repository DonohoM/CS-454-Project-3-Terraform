# Example inputs. Copy to terraform.tfvars, which Terraform loads
# automatically and Git ignores:
#
#   cp terraform.tfvars.example terraform.tfvars
#
# No secrets belong in this file.

# Host port for the API (1024-65535). Changing it replaces only the API container.
host_port = 8080

# Label used in every resource name. Changing it replaces the whole stack,
# including the Redis volume and its data.
environment = "dev"

# Images. Use explicit tags, never "latest".
api_image   = "cs454-project3-api:1.0"
redis_image = "redis:7-alpine"
