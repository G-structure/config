# AWS Foundation: Networking Layer
# Core VPC, subnets, internet gateway, and routing
# This infrastructure rarely changes and is shared by all services
{ lib, ... }:

{
  # Terraform configuration
  terraform = {
    required_version = ">= 1.10.0";
    required_providers = {
      aws = {
        source = "hashicorp/aws";
        version = "~> 5.0";
      };
    };

    backend.s3 = {
      bucket = "wikigen-terraform-state";
      key = "foundation/network.tfstate";
      region = "us-west-2";
      encrypt = true;
      use_lockfile = true;
    };
  };

  provider.aws = {
    region = "us-west-2";
    default_tags = {
      tags = {
        Environment = "production";
        ManagedBy = "terraform";
        Owner = "wikigen";
        Layer = "foundation";
      };
    };
  };

  # Variables
  variable = {
    vpc_cidr = {
      type = "string";
      default = "10.0.0.0/16";
      description = "CIDR block for VPC";
    };

    public_subnet_cidrs = {
      type = "list(string)";
      default = [ "10.0.1.0/24" "10.0.2.0/24" ];
      description = "CIDR blocks for public subnets";
    };

    private_subnet_cidrs = {
      type = "list(string)";
      default = [ "10.0.10.0/24" "10.0.11.0/24" ];
      description = "CIDR blocks for private subnets";
    };
  };

  # Data sources
  data.aws_availability_zones.available = {
    state = "available";
  };

  # VPC
  resource.aws_vpc.main = {
    cidr_block = "\${var.vpc_cidr}";
    enable_dns_hostnames = true;
    enable_dns_support = true;

    tags = {
      Name = "wikigen-vpc";
    };
  };

  # Internet Gateway
  resource.aws_internet_gateway.main = {
    vpc_id = "\${aws_vpc.main.id}";

    tags = {
      Name = "wikigen-igw";
    };
  };

  # Public Subnets
  resource.aws_subnet.public = {
    count = "\${length(var.public_subnet_cidrs)}";
    vpc_id = "\${aws_vpc.main.id}";
    cidr_block = "\${var.public_subnet_cidrs[count.index]}";
    availability_zone = "\${data.aws_availability_zones.available.names[count.index]}";
    map_public_ip_on_launch = true;

    tags = {
      Name = "wikigen-public-subnet-\${count.index + 1}";
      Type = "public";
    };
  };

  # Private Subnets
  resource.aws_subnet.private = {
    count = "\${length(var.private_subnet_cidrs)}";
    vpc_id = "\${aws_vpc.main.id}";
    cidr_block = "\${var.private_subnet_cidrs[count.index]}";
    availability_zone = "\${data.aws_availability_zones.available.names[count.index]}";
    map_public_ip_on_launch = false;

    tags = {
      Name = "wikigen-private-subnet-\${count.index + 1}";
      Type = "private";
    };
  };

  # Route table for public subnets
  resource.aws_route_table.public = {
    vpc_id = "\${aws_vpc.main.id}";

    tags = {
      Name = "wikigen-public-rt";
    };
  };

  # Route for internet access
  resource.aws_route.public_internet = {
    route_table_id = "\${aws_route_table.public.id}";
    destination_cidr_block = "0.0.0.0/0";
    gateway_id = "\${aws_internet_gateway.main.id}";
  };

  # Associate public subnets with route table
  resource.aws_route_table_association.public = {
    count = "\${length(var.public_subnet_cidrs)}";
    subnet_id = "\${aws_subnet.public[count.index].id}";
    route_table_id = "\${aws_route_table.public.id}";
  };

  # Outputs for use by other modules via remote state
  output.vpc_id = {
    value = "\${aws_vpc.main.id}";
    description = "ID of the VPC";
  };

  output.vpc_cidr = {
    value = "\${aws_vpc.main.cidr_block}";
    description = "CIDR block of the VPC";
  };

  output.public_subnet_ids = {
    value = "\${aws_subnet.public[*].id}";
    description = "IDs of public subnets";
  };

  output.private_subnet_ids = {
    value = "\${aws_subnet.private[*].id}";
    description = "IDs of private subnets";
  };

  output.internet_gateway_id = {
    value = "\${aws_internet_gateway.main.id}";
    description = "ID of the internet gateway";
  };

  output.public_route_table_id = {
    value = "\${aws_route_table.public.id}";
    description = "ID of the public route table";
  };
}
