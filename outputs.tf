output "api_url" {
  description = "Local HTTP endpoint for the API."
  value       = "http://localhost:${var.host_port}"
}

output "api_container" {
  description = "Name of the API container."
  value       = docker_container.api.name
}

output "redis_container" {
  description = "Name of the Redis container, which is also its DNS name on the private network."
  value       = docker_container.redis.name
}

output "redis_volume" {
  description = "Named volume holding Redis data."
  value       = docker_volume.redis_data.name
}
