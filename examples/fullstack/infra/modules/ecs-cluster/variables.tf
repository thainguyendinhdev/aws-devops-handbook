variable "name" {
  description = "Tiền tố <project>-<env>, ví dụ demo-dev"
  type        = string
}

variable "container_insights" {
  description = "disabled | enabled | enhanced"
  type        = string
  default     = "disabled"
}
