data "aws_availability_zones" "available" { state = "available" }

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)
  private_subnets = [for index, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, index)]
  public_subnets = [for index, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, index + 8)]
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.21.0"
  name = var.name
  cidr = var.vpc_cidr
  azs = local.azs
  private_subnets = local.private_subnets
  public_subnets = local.public_subnets
  enable_nat_gateway = true
  single_nat_gateway = true
  enable_dns_hostnames = true
}

module "agent_eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.36.0"
  cluster_name = var.name
  cluster_version = var.kubernetes_version
  cluster_endpoint_public_access = true
  enable_cluster_creator_admin_permissions = true
  vpc_id = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets
  eks_managed_node_groups = {
    agent_test = {
      instance_types = var.node_instance_types
      min_size = var.node_min_size
      max_size = var.node_max_size
      desired_size = var.node_desired_size
      labels = { role = "agent-test" }
    }
  }
  cluster_addons = {
    coredns = { most_recent = true }
    kube-proxy = { most_recent = true }
    vpc-cni = { most_recent = true }
    aws-ebs-csi-driver = { most_recent = true }
  }
}
