output "stack" {
  description = "Toàn bộ output của stack (terraform output -json stack)"
  value       = module.stack
}

output "github_environment_variables" {
  value = module.stack.github_environment_variables
}
