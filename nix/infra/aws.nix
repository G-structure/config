# AWS Infrastructure using Terranix
{ lib, ... }:

{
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
      key = "global/terraform.tfstate";
      region = "us-west-2";
      encrypt = true;
      # Use native S3 locking (Terraform 1.10+) - no DynamoDB needed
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

  # Security Group for EC2 instances
  resource.aws_security_group.instance = {
    name = "wikigen-instance-sg";
    description = "Security group for EC2 instances";
    vpc_id = "\${aws_vpc.main.id}";

    ingress = [
      {
        from_port = 22;
        to_port = 22;
        protocol = "tcp";
        cidr_blocks = [ "0.0.0.0/0" ];
        ipv6_cidr_blocks = [];
        prefix_list_ids = [];
        security_groups = [];
        self = false;
        description = "SSH access";
      }
      {
        from_port = 80;
        to_port = 80;
        protocol = "tcp";
        cidr_blocks = [ "0.0.0.0/0" ];
        ipv6_cidr_blocks = [];
        prefix_list_ids = [];
        security_groups = [];
        self = false;
        description = "HTTP access";
      }
      {
        from_port = 443;
        to_port = 443;
        protocol = "tcp";
        cidr_blocks = [ "0.0.0.0/0" ];
        ipv6_cidr_blocks = [];
        prefix_list_ids = [];
        security_groups = [];
        self = false;
        description = "HTTPS access";
      }
    ];

    egress = [
      {
        from_port = 0;
        to_port = 0;
        protocol = "-1";
        cidr_blocks = [ "0.0.0.0/0" ];
        ipv6_cidr_blocks = [];
        prefix_list_ids = [];
        security_groups = [];
        self = false;
        description = "Allow all outbound traffic";
      }
    ];

    tags = {
      Name = "wikigen-instance-sg";
    };
  };

  # S3 bucket for artifacts
  resource.aws_s3_bucket.artifacts = {
    bucket = "wikigen-artifacts";

    tags = {
      Name = "wikigen-artifacts";
      Purpose = "Store build artifacts and images";
    };
  };

  resource.aws_s3_bucket_versioning.artifacts = {
    bucket = "\${aws_s3_bucket.artifacts.id}";
    versioning_configuration = {
      status = "Enabled";
    };
  };

  # ECR repository for Docker images
  resource.aws_ecr_repository.app = {
    name = "wikigen/app";
    image_tag_mutability = "MUTABLE";

    image_scanning_configuration = {
      scan_on_push = true;
    };

    tags = {
      Name = "wikigen-app";
    };
  };

  # Outputs
  output.vpc_id = {
    value = "\${aws_vpc.main.id}";
    description = "ID of the VPC";
  };

  output.public_subnet_ids = {
    value = "\${aws_subnet.public[*].id}";
    description = "IDs of public subnets";
  };

  output.security_group_id = {
    value = "\${aws_security_group.instance.id}";
    description = "ID of the instance security group";
  };

  output.ecr_repository_url = {
    value = "\${aws_ecr_repository.app.repository_url}";
    description = "URL of the ECR repository";
  };
}