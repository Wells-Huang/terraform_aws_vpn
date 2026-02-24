provider "aws" {
  region = var.aws_region
}

# =============================================
# 1. 建立 VPC 和基本網路基礎設施
# =============================================
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = { Name = "cvpn-vpc" }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.subnet_cidr
  map_public_ip_on_launch = true
  availability_zone       = "${var.aws_region}a"
  tags = { Name = "cvpn-subnet" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags = { Name = "cvpn-igw" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "cvpn-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# =============================================
# 2. 匯入 Server 及 Client 憑證至 ACM
# =============================================
resource "aws_acm_certificate" "server" {
  private_key       = file("${path.module}/certs/server.domain.tld.key")
  certificate_body  = file("${path.module}/certs/server.domain.tld.crt")
  certificate_chain = file("${path.module}/certs/ca.crt")
  
  tags = { Name = "cvpn-server-cert" }
}

resource "aws_acm_certificate" "client" {
  private_key       = file("${path.module}/certs/client1.domain.tld.key")
  certificate_body  = file("${path.module}/certs/client1.domain.tld.crt")
  certificate_chain = file("${path.module}/certs/ca.crt")

  tags = { Name = "cvpn-client-cert" }
}

# =============================================
# 3. 建立 Client VPN Endpoint 與安全群組
# =============================================
resource "aws_security_group" "vpn_sg" {
  name        = "cvpn-sg"
  description = "Security group for Client VPN"
  vpc_id      = aws_vpc.main.id

  # 允許所有的對外出網，這是存取網際網路所必需的
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "cvpn-sg" }
}

# 允許從 VPN SG 進入 VPC 的本機網路 (確保能存取 VPC 內部資源)
resource "aws_security_group_rule" "vpc_ingress" {
  type                     = "ingress"
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  security_group_id        = aws_vpc.main.default_security_group_id
  source_security_group_id = aws_security_group.vpn_sg.id
}

resource "aws_ec2_client_vpn_endpoint" "vpn" {
  description            = "Client VPN Endpoint for learning"
  server_certificate_arn = aws_acm_certificate.server.arn
  client_cidr_block      = var.client_vpn_cidr
  vpc_id                 = aws_vpc.main.id
  security_group_ids     = [aws_security_group.vpn_sg.id]

  # 分割通道(Split Tunnel)：若為 false，所有的流量都會導向 VPN
  # 這個教學範例為 false，讓網際網路流量也會走 AWS
  split_tunnel = false

  authentication_options {
    type                       = "certificate-authentication"
    root_certificate_chain_arn = aws_acm_certificate.client.arn
  }

  connection_log_options {
    enabled = false
  }

  # 設定外部 DNS 以解析網際網路要求
  dns_servers = ["8.8.8.8", "1.1.1.1"]
  
  tags = { Name = "cvpn-endpoint" }
}

# =============================================
# 4. 目標網路關聯 (Target Network Association)
# =============================================
resource "aws_ec2_client_vpn_network_association" "vpn_assoc" {
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.vpn.id
  subnet_id              = aws_subnet.public.id
}

# =============================================
# 5. 授權規則 (Authorization Rule)
# =============================================
# 允許存取 VPC 資源
resource "aws_ec2_client_vpn_authorization_rule" "vpc_auth" {
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.vpn.id
  target_network_cidr    = aws_vpc.main.cidr_block
  authorize_all_groups   = true
  description            = "Allow access to VPC"
}

# 允許存取外部網際網路 (0.0.0.0/0)
resource "aws_ec2_client_vpn_authorization_rule" "internet_auth" {
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.vpn.id
  target_network_cidr    = "0.0.0.0/0"
  authorize_all_groups   = true
  description            = "Allow access to Internet"
}

# =============================================
# 6. 網際網路路由 (Internet Route)
# =============================================
resource "aws_ec2_client_vpn_route" "internet_route" {
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.vpn.id
  destination_cidr_block = "0.0.0.0/0"
  target_vpc_subnet_id   = aws_ec2_client_vpn_network_association.vpn_assoc.subnet_id
}
