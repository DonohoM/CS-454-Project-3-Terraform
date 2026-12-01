variable "host_port" {
  description = "Host port for the HTTP API. Choose a free, unprivileged local port."
  type        = number
  default     = 8080

  validation {
    condition     = var.host_port >= 1024 && var.host_port <= 65535
    error_message = "Use an unprivileged TCP port between 1024 and 65535."
  }
}

variable "environment" {
  description = "Short label used in every resource name (example: dev). Changing it replaces everything, including the Redis volume."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,15}$", var.environment))
    error_message = "Use 1-16 lowercase letters, digits, or hyphens, starting with a letter."
  }
}

variable "api_image" {
  description = "Locally built API image. Must exist before planning; see the README."
  type        = string
  default     = "cs454-project3-api:1.0"
}

variable "redis_image" {
  description = "Redis image with an explicit tag."
  type        = string
  default     = "redis:7-alpine"
}
