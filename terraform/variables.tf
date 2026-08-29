variable "aws_region" { type = string }
variable "name" { type = string, default = "intelligent-observability-agent-test" }
variable "vpc_cidr" { type = string, default = "10.52.0.0/16" }
variable "kubernetes_version" { type = string, default = "1.31" }
variable "node_instance_types" { type = list(string), default = ["m6i.large"] }
variable "node_desired_size" { type = number, default = 2 }
variable "node_min_size" { type = number, default = 2 }
variable "node_max_size" { type = number, default = 4 }
variable "tags" { type = map(string), default = {} }
