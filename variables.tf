variable "aws_region" {
  description = "AWS 區域"
  default     = "ap-northeast-1"
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  default     = "10.0.0.0/16"
}

variable "subnet_cidr" {
  description = "Public Subnet CIDR"
  default     = "10.0.1.0/24"
}

variable "client_vpn_cidr" {
  description = "Client VPN 的虛擬 IP 網段 (/22 到 /12 之間且不可與 VPC 重疊)"
  default     = "10.10.0.0/22"
}
