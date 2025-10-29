# Extending AWS Infrastructure

Practical guide to adding new services, modifying existing infrastructure, and implementing advanced patterns.

---

## Overview

This guide demonstrates how to extend the AWS infrastructure with real-world examples. The modular architecture makes it easy to add new services, customize existing ones, and implement complex deployment patterns.

---

## Quick Reference

### Adding New Services

1. Create service modules in `nix/infra/aws/services/SERVICENAME/`
2. Create composition in `nix/infra/aws/compositions/SERVICENAME-stack.nix`
3. Register in `flake.nix` as `tf-aws-SERVICENAME-stack`
4. Build and deploy: `nix build .#tf-aws-SERVICENAME-stack`

### Modifying Existing Services

1. Edit the module file directly
2. Rebuild: `nix build .#tf-aws-SERVICENAME-stack`
3. Apply changes: `cd result && terraform apply`

### Using Remote State

```nix
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  # Now reference outputs:
  vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";
  kms_key_arn = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";
}
```

---

## Example 1: Web Application Service

Let's create a complete web application service with:
- EC2 instance running a web server
- Application Load Balancer (ALB)
- Auto Scaling Group
- RDS PostgreSQL database
- ElastiCache Redis cluster

### Step 1: IAM Role

```nix
# nix/infra/aws/services/webapp/iam.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useSharedKMS
    remoteState.useSharedS3
  ];

  data.aws_caller_identity.current = {};
  data.aws_region.current = {};

  # IAM role for web app instances
  resource.aws_iam_role.webapp = {
    name = "webapp-instance-role";
    description = "IAM role for web application EC2 instances";

    assume_role_policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Principal.Service = "ec2.amazonaws.com";
        Action = "sts:AssumeRole";
      }];
    };

    tags = {
      Name = "webapp-instance-role";
      Service = "webapp";
    };
  };

  # KMS decrypt for SOPS secrets
  resource.aws_iam_role_policy.webapp_kms = {
    name = "webapp-kms-decrypt";
    role = "\${aws_iam_role.webapp.id}";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = ["kms:Decrypt", "kms:DescribeKey"];
        Resource = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";
      }];
    };
  };

  # S3 read access for static assets
  resource.aws_iam_role_policy.webapp_s3_read = {
    name = "webapp-s3-read";
    role = "\${aws_iam_role.webapp.id}";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = ["s3:GetObject", "s3:ListBucket"];
        Resource = [
          "\${data.terraform_remote_state.s3.outputs.artifacts_bucket_arn}"
          "\${data.terraform_remote_state.s3.outputs.artifacts_bucket_arn}/*"
        ];
      }];
    };
  };

  # CloudWatch Logs
  resource.aws_iam_role_policy.webapp_cloudwatch = {
    name = "webapp-cloudwatch";
    role = "\${aws_iam_role.webapp.id}";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = [
          "logs:CreateLogGroup"
          "logs:CreateLogStream"
          "logs:PutLogEvents"
        ];
        Resource = "arn:aws:logs:\${data.aws_region.current.name}:\${data.aws_caller_identity.current.account_id}:log-group:/aws/webapp/*";
      }];
    };
  };

  # SSM for debugging
  resource.aws_iam_role_policy_attachment.webapp_ssm = {
    role = "\${aws_iam_role.webapp.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # Instance profile
  resource.aws_iam_instance_profile.webapp = {
    name = "webapp-instance-profile";
    role = "\${aws_iam_role.webapp.name}";

    tags = {
      Name = "webapp-instance-profile";
      Service = "webapp";
    };
  };

  # Outputs
  output.webapp_iam_role_arn = {
    value = "\${aws_iam_role.webapp.arn}";
  };

  output.webapp_instance_profile_name = {
    value = "\${aws_iam_instance_profile.webapp.name}";
  };
}
```

### Step 2: Security Groups

```nix
# nix/infra/aws/services/webapp/security-groups.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [ remoteState.useFoundationNetwork ];

  # ALB security group
  resource.aws_security_group.webapp_alb = {
    name = "webapp-alb-sg";
    description = "Security group for web application load balancer";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "webapp-alb-sg";
      Service = "webapp";
    };
  };

  # Allow HTTP from internet
  resource.aws_security_group_rule.alb_http = {
    type = "ingress";
    from_port = 80;
    to_port = 80;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.webapp_alb.id}";
    description = "HTTP from internet";
  };

  # Allow HTTPS from internet
  resource.aws_security_group_rule.alb_https = {
    type = "ingress";
    from_port = 443;
    to_port = 443;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.webapp_alb.id}";
    description = "HTTPS from internet";
  };

  # ALB egress to app instances
  resource.aws_security_group_rule.alb_egress = {
    type = "egress";
    from_port = 8080;
    to_port = 8080;
    protocol = "tcp";
    source_security_group_id = "\${aws_security_group.webapp_instances.id}";
    security_group_id = "\${aws_security_group.webapp_alb.id}";
    description = "To app instances";
  };

  # App instances security group
  resource.aws_security_group.webapp_instances = {
    name = "webapp-instances-sg";
    description = "Security group for web application instances";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "webapp-instances-sg";
      Service = "webapp";
    };
  };

  # Allow traffic from ALB
  resource.aws_security_group_rule.instances_from_alb = {
    type = "ingress";
    from_port = 8080;
    to_port = 8080;
    protocol = "tcp";
    source_security_group_id = "\${aws_security_group.webapp_alb.id}";
    security_group_id = "\${aws_security_group.webapp_instances.id}";
    description = "From ALB";
  };

  # Allow SSH for management
  resource.aws_security_group_rule.instances_ssh = {
    type = "ingress";
    from_port = 22;
    to_port = 22;
    protocol = "tcp";
    cidr_blocks = ["\${data.terraform_remote_state.network.outputs.vpc_cidr}"];
    security_group_id = "\${aws_security_group.webapp_instances.id}";
    description = "SSH from VPC";
  };

  # Allow all outbound
  resource.aws_security_group_rule.instances_egress = {
    type = "egress";
    from_port = 0;
    to_port = 0;
    protocol = "-1";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.webapp_instances.id}";
    description = "All outbound";
  };

  # Database security group
  resource.aws_security_group.webapp_db = {
    name = "webapp-db-sg";
    description = "Security group for PostgreSQL database";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "webapp-db-sg";
      Service = "webapp";
    };
  };

  # Allow PostgreSQL from app instances
  resource.aws_security_group_rule.db_from_instances = {
    type = "ingress";
    from_port = 5432;
    to_port = 5432;
    protocol = "tcp";
    source_security_group_id = "\${aws_security_group.webapp_instances.id}";
    security_group_id = "\${aws_security_group.webapp_db.id}";
    description = "PostgreSQL from app instances";
  };

  # Redis security group
  resource.aws_security_group.webapp_redis = {
    name = "webapp-redis-sg";
    description = "Security group for Redis cluster";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "webapp-redis-sg";
      Service = "webapp";
    };
  };

  # Allow Redis from app instances
  resource.aws_security_group_rule.redis_from_instances = {
    type = "ingress";
    from_port = 6379;
    to_port = 6379;
    protocol = "tcp";
    source_security_group_id = "\${aws_security_group.webapp_instances.id}";
    security_group_id = "\${aws_security_group.webapp_redis.id}";
    description = "Redis from app instances";
  };

  # Outputs
  output.webapp_alb_sg_id = {
    value = "\${aws_security_group.webapp_alb.id}";
  };

  output.webapp_instances_sg_id = {
    value = "\${aws_security_group.webapp_instances.id}";
  };

  output.webapp_db_sg_id = {
    value = "\${aws_security_group.webapp_db.id}";
  };

  output.webapp_redis_sg_id = {
    value = "\${aws_security_group.webapp_redis.id}";
  };
}
```

### Step 3: Database and Cache

```nix
# nix/infra/aws/services/webapp/database.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  variable = {
    db_instance_class = {
      type = "string";
      default = "db.t3.micro";
      description = "RDS instance class";
    };

    db_allocated_storage = {
      type = "number";
      default = 20;
      description = "Database storage in GB";
    };

    db_name = {
      type = "string";
      default = "webapp";
      description = "Database name";
    };

    db_username = {
      type = "string";
      default = "webapp_admin";
      description = "Database master username";
    };

    db_password = {
      type = "string";
      sensitive = true;
      description = "Database master password";
    };
  };

  # DB subnet group
  resource.aws_db_subnet_group.webapp = {
    name = "webapp-db-subnet-group";
    subnet_ids = "\${data.terraform_remote_state.network.outputs.private_subnet_ids}";

    tags = {
      Name = "webapp-db-subnet-group";
      Service = "webapp";
    };
  };

  # RDS PostgreSQL instance
  resource.aws_db_instance.webapp = {
    identifier = "webapp-postgres";
    engine = "postgres";
    engine_version = "15.4";
    instance_class = "\${var.db_instance_class}";
    allocated_storage = "\${var.db_allocated_storage}";
    storage_type = "gp3";
    storage_encrypted = true;
    kms_key_id = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";

    db_name = "\${var.db_name}";
    username = "\${var.db_username}";
    password = "\${var.db_password}";

    db_subnet_group_name = "\${aws_db_subnet_group.webapp.name}";
    vpc_security_group_ids = ["\${aws_security_group.webapp_db.id}"];

    backup_retention_period = 7;
    backup_window = "03:00-04:00";
    maintenance_window = "mon:04:00-mon:05:00";

    skip_final_snapshot = false;
    final_snapshot_identifier = "webapp-final-snapshot";

    enabled_cloudwatch_logs_exports = ["postgresql" "upgrade"];

    tags = {
      Name = "webapp-postgres";
      Service = "webapp";
    };
  };

  # ElastiCache subnet group
  resource.aws_elasticache_subnet_group.webapp = {
    name = "webapp-redis-subnet-group";
    subnet_ids = "\${data.terraform_remote_state.network.outputs.private_subnet_ids}";
  };

  # ElastiCache Redis cluster
  resource.aws_elasticache_cluster.webapp = {
    cluster_id = "webapp-redis";
    engine = "redis";
    engine_version = "7.0";
    node_type = "cache.t3.micro";
    num_cache_nodes = 1;
    parameter_group_name = "default.redis7";
    port = 6379;

    subnet_group_name = "\${aws_elasticache_subnet_group.webapp.name}";
    security_group_ids = ["\${aws_security_group.webapp_redis.id}"];

    tags = {
      Name = "webapp-redis";
      Service = "webapp";
    };
  };

  # Outputs
  output.db_endpoint = {
    value = "\${aws_db_instance.webapp.endpoint}";
    description = "PostgreSQL endpoint";
  };

  output.db_name = {
    value = "\${aws_db_instance.webapp.db_name}";
  };

  output.redis_endpoint = {
    value = "\${aws_elasticache_cluster.webapp.cache_nodes[0].address}";
    description = "Redis endpoint";
  };
}
```

### Step 4: Load Balancer and Auto Scaling

```nix
# nix/infra/aws/services/webapp/compute.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
  ];

  variable = {
    webapp_ami_id = {
      type = "string";
      description = "AMI ID for webapp instances";
    };

    webapp_instance_type = {
      type = "string";
      default = "t3.small";
    };

    min_size = {
      type = "number";
      default = 2;
      description = "Minimum number of instances";
    };

    max_size = {
      type = "number";
      default = 10;
      description = "Maximum number of instances";
    };

    desired_capacity = {
      type = "number";
      default = 2;
      description = "Desired number of instances";
    };
  };

  # Application Load Balancer
  resource.aws_lb.webapp = {
    name = "webapp-alb";
    internal = false;
    load_balancer_type = "application";
    security_groups = ["\${aws_security_group.webapp_alb.id}"];
    subnets = "\${data.terraform_remote_state.network.outputs.public_subnet_ids}";

    enable_deletion_protection = false;
    enable_http2 = true;
    enable_cross_zone_load_balancing = true;

    tags = {
      Name = "webapp-alb";
      Service = "webapp";
    };
  };

  # Target group
  resource.aws_lb_target_group.webapp = {
    name = "webapp-tg";
    port = 8080;
    protocol = "HTTP";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";
    target_type = "instance";

    health_check = {
      enabled = true;
      path = "/health";
      port = "traffic-port";
      protocol = "HTTP";
      healthy_threshold = 2;
      unhealthy_threshold = 3;
      timeout = 5;
      interval = 30;
      matcher = "200";
    };

    deregistration_delay = 30;

    tags = {
      Name = "webapp-tg";
      Service = "webapp";
    };
  };

  # HTTP listener (redirect to HTTPS)
  resource.aws_lb_listener.webapp_http = {
    load_balancer_arn = "\${aws_lb.webapp.arn}";
    port = 80;
    protocol = "HTTP";

    default_action = {
      type = "redirect";
      redirect = {
        port = "443";
        protocol = "HTTPS";
        status_code = "HTTP_301";
      };
    };
  };

  # HTTPS listener (TODO: add ACM certificate)
  # resource.aws_lb_listener.webapp_https = {
  #   load_balancer_arn = "\${aws_lb.webapp.arn}";
  #   port = 443;
  #   protocol = "HTTPS";
  #   ssl_policy = "ELBSecurityPolicy-TLS-1-2-2017-01";
  #   certificate_arn = "...";
  #
  #   default_action = {
  #     type = "forward";
  #     target_group_arn = "\${aws_lb_target_group.webapp.arn}";
  #   };
  # };

  # Launch template
  resource.aws_launch_template.webapp = {
    name = "webapp-lt";
    image_id = "\${var.webapp_ami_id}";
    instance_type = "\${var.webapp_instance_type}";

    iam_instance_profile = {
      name = "\${aws_iam_instance_profile.webapp.name}";
    };

    vpc_security_group_ids = ["\${aws_security_group.webapp_instances.id}"];

    monitoring = {
      enabled = true;
    };

    metadata_options = {
      http_endpoint = "enabled";
      http_tokens = "required";
      http_put_response_hop_limit = 1;
    };

    user_data = builtins.toFile "user-data.sh" ''
      #!/bin/bash
      # User data for instance initialization
      echo "Starting webapp instance" | systemd-cat -t webapp-init
    '';

    tag_specifications = [{
      resource_type = "instance";
      tags = {
        Name = "webapp-instance";
        Service = "webapp";
      };
    }];
  };

  # Auto Scaling Group
  resource.aws_autoscaling_group.webapp = {
    name = "webapp-asg";
    vpc_zone_identifier = "\${data.terraform_remote_state.network.outputs.private_subnet_ids}";
    target_group_arns = ["\${aws_lb_target_group.webapp.arn}"];

    min_size = "\${var.min_size}";
    max_size = "\${var.max_size}";
    desired_capacity = "\${var.desired_capacity}";

    health_check_type = "ELB";
    health_check_grace_period = 300;

    launch_template = {
      id = "\${aws_launch_template.webapp.id}";
      version = "$Latest";
    };

    tag = [{
      key = "Name";
      value = "webapp-asg-instance";
      propagate_at_launch = true;
    }];
  };

  # Auto Scaling Policies
  resource.aws_autoscaling_policy.scale_up = {
    name = "webapp-scale-up";
    autoscaling_group_name = "\${aws_autoscaling_group.webapp.name}";
    adjustment_type = "ChangeInCapacity";
    scaling_adjustment = 1;
    cooldown = 300;
  };

  resource.aws_autoscaling_policy.scale_down = {
    name = "webapp-scale-down";
    autoscaling_group_name = "\${aws_autoscaling_group.webapp.name}";
    adjustment_type = "ChangeInCapacity";
    scaling_adjustment = -1;
    cooldown = 300;
  };

  # CloudWatch alarms for auto scaling
  resource.aws_cloudwatch_metric_alarm.high_cpu = {
    alarm_name = "webapp-high-cpu";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 2;
    metric_name = "CPUUtilization";
    namespace = "AWS/EC2";
    period = 120;
    statistic = "Average";
    threshold = 80;

    dimensions = {
      AutoScalingGroupName = "\${aws_autoscaling_group.webapp.name}";
    };

    alarm_actions = ["\${aws_autoscaling_policy.scale_up.arn}"];
  };

  resource.aws_cloudwatch_metric_alarm.low_cpu = {
    alarm_name = "webapp-low-cpu";
    comparison_operator = "LessThanThreshold";
    evaluation_periods = 2;
    metric_name = "CPUUtilization";
    namespace = "AWS/EC2";
    period = 120;
    statistic = "Average";
    threshold = 20;

    dimensions = {
      AutoScalingGroupName = "\${aws_autoscaling_group.webapp.name}";
    };

    alarm_actions = ["\${aws_autoscaling_policy.scale_down.arn}"];
  };

  # Outputs
  output.alb_dns_name = {
    value = "\${aws_lb.webapp.dns_name}";
    description = "Load balancer DNS name";
  };

  output.asg_name = {
    value = "\${aws_autoscaling_group.webapp.name}";
  };
}
```

### Step 5: Create Composition

```nix
# nix/infra/aws/compositions/webapp-stack.nix
{ lib, ... }:
{
  imports = [
    ../services/webapp/iam.nix
    ../services/webapp/security-groups.nix
    ../services/webapp/database.nix
    ../services/webapp/compute.nix
  ];

  terraform = {
    required_version = ">= 1.10.0";
    required_providers.aws = {
      source = "hashicorp/aws";
      version = "~> 5.0";
    };

    backend.s3 = {
      bucket = "wikigen-terraform-state";
      key = "services/webapp/main.tfstate";
      region = "us-west-2";
      encrypt = true;
      use_lockfile = true;
    };
  };

  provider.aws = {
    region = "us-west-2";
    default_tags.tags = {
      Environment = "production";
      ManagedBy = "terraform";
      Owner = "wikigen";
      Service = "webapp";
    };
  };
}
```

### Step 6: Register in Flake

```nix
# Add to flake.nix
packages.x86_64-linux.tf-aws-webapp-stack = terranix.lib.terranixConfiguration {
  system = "x86_64-linux";
  modules = [ ./nix/infra/aws/compositions/webapp-stack.nix ];
};

packages.aarch64-darwin.tf-aws-webapp-stack = terranix.lib.terranixConfiguration {
  system = "aarch64-darwin";
  modules = [ ./nix/infra/aws/compositions/webapp-stack.nix ];
};
```

### Step 7: Deploy

```bash
# Build the stack
nix build .#tf-aws-webapp-stack

cd result
terraform init

# Create tfvars
cat > terraform.tfvars <<EOF
webapp_ami_id = "ami-xxxxx"
db_password = "SECURE_PASSWORD"
min_size = 2
max_size = 10
desired_capacity = 2
EOF

# Deploy
terraform plan
terraform apply

# Get outputs
terraform output alb_dns_name
terraform output db_endpoint
terraform output redis_endpoint
```

---

## Example 2: Adding VPN Access

Add VPN access to your VPC for secure remote management.

```nix
# nix/infra/aws/services/vpn/client-vpn.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [ remoteState.useFoundationNetwork ];

  variable = {
    vpn_cidr = {
      type = "string";
      default = "10.1.0.0/22";
      description = "CIDR for VPN clients (must not overlap with VPC)";
    };

    server_certificate_arn = {
      type = "string";
      description = "ACM certificate ARN for VPN server";
    };

    client_certificate_arn = {
      type = "string";
      description = "ACM certificate ARN for VPN clients";
    };
  };

  # CloudWatch log group for VPN connection logs
  resource.aws_cloudwatch_log_group.vpn = {
    name = "/aws/vpn/client-vpn";
    retention_in_days = 7;
  };

  # CloudWatch log stream
  resource.aws_cloudwatch_log_stream.vpn = {
    name = "connection-logs";
    log_group_name = "\${aws_cloudwatch_log_group.vpn.name}";
  };

  # Client VPN endpoint
  resource.aws_ec2_client_vpn_endpoint.main = {
    description = "WikiGen Client VPN";
    server_certificate_arn = "\${var.server_certificate_arn}";
    client_cidr_block = "\${var.vpn_cidr}";

    authentication_options = [{
      type = "certificate-authentication";
      root_certificate_chain_arn = "\${var.client_certificate_arn}";
    }];

    connection_log_options = {
      enabled = true;
      cloudwatch_log_group = "\${aws_cloudwatch_log_group.vpn.name}";
      cloudwatch_log_stream = "\${aws_cloudwatch_log_stream.vpn.name}";
    };

    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";
    security_group_ids = ["\${aws_security_group.vpn.id}"];

    split_tunnel = true;

    tags = {
      Name = "wikigen-client-vpn";
    };
  };

  # VPN security group
  resource.aws_security_group.vpn = {
    name = "client-vpn-sg";
    description = "Security group for Client VPN";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    egress = [{
      from_port = 0;
      to_port = 0;
      protocol = "-1";
      cidr_blocks = ["0.0.0.0/0"];
    }];

    tags = {
      Name = "client-vpn-sg";
    };
  };

  # Associate VPN with subnets
  resource.aws_ec2_client_vpn_network_association.subnet = {
    count = 2;
    client_vpn_endpoint_id = "\${aws_ec2_client_vpn_endpoint.main.id}";
    subnet_id = "\${data.terraform_remote_state.network.outputs.private_subnet_ids[count.index]}";
  };

  # Authorization rule - allow access to VPC CIDR
  resource.aws_ec2_client_vpn_authorization_rule.vpn_to_vpc = {
    client_vpn_endpoint_id = "\${aws_ec2_client_vpn_endpoint.main.id}";
    target_network_cidr = "\${data.terraform_remote_state.network.outputs.vpc_cidr}";
    authorize_all_groups = true;
    description = "Allow VPN clients to access VPC resources";
  };

  # Authorization rule - allow internet access
  resource.aws_ec2_client_vpn_authorization_rule.vpn_to_internet = {
    client_vpn_endpoint_id = "\${aws_ec2_client_vpn_endpoint.main.id}";
    target_network_cidr = "0.0.0.0/0";
    authorize_all_groups = true;
    description = "Allow VPN clients internet access";
  };

  # Route for VPN to access VPC
  resource.aws_ec2_client_vpn_route.vpn_to_vpc = {
    count = 2;
    client_vpn_endpoint_id = "\${aws_ec2_client_vpn_endpoint.main.id}";
    destination_cidr_block = "\${data.terraform_remote_state.network.outputs.vpc_cidr}";
    target_vpc_subnet_id = "\${aws_ec2_client_vpn_network_association.subnet[count.index].subnet_id}";
  };

  # Outputs
  output.vpn_endpoint_id = {
    value = "\${aws_ec2_client_vpn_endpoint.main.id}";
  };

  output.vpn_dns_name = {
    value = "\${aws_ec2_client_vpn_endpoint.main.dns_name}";
  };
}
```

---

## Example 3: Adding Monitoring Stack

Add comprehensive monitoring with Prometheus, Grafana, and Loki.

```nix
# nix/infra/aws/services/monitoring/compute.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  variable = {
    monitoring_ami_id = {
      type = "string";
      description = "AMI with Prometheus, Grafana, and Loki pre-installed";
    };

    monitoring_instance_type = {
      type = "string";
      default = "t3.medium";
    };

    grafana_admin_password = {
      type = "string";
      sensitive = true;
      description = "Grafana admin password";
    };
  };

  # Security group
  resource.aws_security_group.monitoring = {
    name = "monitoring-sg";
    description = "Security group for monitoring stack";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "monitoring-sg";
      Service = "monitoring";
    };
  };

  # Prometheus (9090)
  resource.aws_security_group_rule.prometheus = {
    type = "ingress";
    from_port = 9090;
    to_port = 9090;
    protocol = "tcp";
    cidr_blocks = ["\${data.terraform_remote_state.network.outputs.vpc_cidr}"];
    security_group_id = "\${aws_security_group.monitoring.id}";
    description = "Prometheus from VPC";
  };

  # Grafana (3000)
  resource.aws_security_group_rule.grafana = {
    type = "ingress";
    from_port = 3000;
    to_port = 3000;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];  # TODO: Restrict to VPN or specific IPs
    security_group_id = "\${aws_security_group.monitoring.id}";
    description = "Grafana web UI";
  };

  # Loki (3100)
  resource.aws_security_group_rule.loki = {
    type = "ingress";
    from_port = 3100;
    to_port = 3100;
    protocol = "tcp";
    cidr_blocks = ["\${data.terraform_remote_state.network.outputs.vpc_cidr}"];
    security_group_id = "\${aws_security_group.monitoring.id}";
    description = "Loki from VPC";
  };

  # SSH
  resource.aws_security_group_rule.monitoring_ssh = {
    type = "ingress";
    from_port = 22;
    to_port = 22;
    protocol = "tcp";
    cidr_blocks = ["\${data.terraform_remote_state.network.outputs.vpc_cidr}"];
    security_group_id = "\${aws_security_group.monitoring.id}";
    description = "SSH from VPC";
  };

  # Egress
  resource.aws_security_group_rule.monitoring_egress = {
    type = "egress";
    from_port = 0;
    to_port = 0;
    protocol = "-1";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.monitoring.id}";
  };

  # EBS volume for metrics storage
  resource.aws_ebs_volume.monitoring_data = {
    availability_zone = "\${data.aws_availability_zones.available.names[0]}";
    size = 100;
    type = "gp3";
    encrypted = true;
    kms_key_id = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";

    tags = {
      Name = "monitoring-data";
      Service = "monitoring";
    };
  };

  # EC2 instance
  resource.aws_instance.monitoring = {
    ami = "\${var.monitoring_ami_id}";
    instance_type = "\${var.monitoring_instance_type}";
    subnet_id = "\${data.terraform_remote_state.network.outputs.private_subnet_ids[0]}";
    vpc_security_group_ids = ["\${aws_security_group.monitoring.id}"];
    iam_instance_profile = "\${aws_iam_instance_profile.monitoring.name}";

    root_block_device = {
      volume_type = "gp3";
      volume_size = 20;
      encrypted = true;
    };

    user_data = ''
      #!/bin/bash
      # Mount data volume
      mkfs -t ext4 /dev/xvdf || true
      mkdir -p /mnt/monitoring-data
      mount /dev/xvdf /mnt/monitoring-data
      echo "/dev/xvdf /mnt/monitoring-data ext4 defaults,nofail 0 2" >> /etc/fstab

      # Configure Grafana admin password
      grafana-cli admin reset-admin-password "\${var.grafana_admin_password}"
    '';

    tags = {
      Name = "monitoring-server";
      Service = "monitoring";
    };
  };

  # Attach data volume
  resource.aws_volume_attachment.monitoring_data = {
    device_name = "/dev/xvdf";
    volume_id = "\${aws_ebs_volume.monitoring_data.id}";
    instance_id = "\${aws_instance.monitoring.id}";
  };

  # Elastic IP
  resource.aws_eip.monitoring = {
    domain = "vpc";
    tags = {
      Name = "monitoring-eip";
      Service = "monitoring";
    };
  };

  resource.aws_eip_association.monitoring = {
    instance_id = "\${aws_instance.monitoring.id}";
    allocation_id = "\${aws_eip.monitoring.id}";
  };

  # Outputs
  output.monitoring_ip = {
    value = "\${aws_eip.monitoring.public_ip}";
  };

  output.grafana_url = {
    value = "http://\${aws_eip.monitoring.public_ip}:3000";
  };

  output.prometheus_url = {
    value = "http://\${aws_eip.monitoring.public_ip}:9090";
  };
}
```

---

## Advanced Patterns

### Multi-Region Deployment

```nix
# Define provider aliases for multiple regions
provider.aws = {
  region = "us-west-2";
  alias = "primary";
  default_tags.tags = { Region = "primary"; };
};

provider.aws = {
  region = "us-east-1";
  alias = "secondary";
  default_tags.tags = { Region = "secondary"; };
};

# Use provider in resources
resource.aws_instance.primary_instance = {
  provider = "aws.primary";
  # ...
};

resource.aws_instance.secondary_instance = {
  provider = "aws.secondary";
  # ...
};
```

### Conditional Resources

```nix
variable.enable_backups = {
  type = "bool";
  default = true;
};

# Only create backup resources if enabled
resource.aws_backup_plan.webapp = {
  count = "\${var.enable_backups ? 1 : 0}";
  name = "webapp-backup-plan";
  # ...
};
```

### Dynamic Blocks

```nix
variable.ingress_rules = {
  type = "list(object({ port = number, description = string }))";
  default = [
    { port = 80, description = "HTTP" }
    { port = 443, description = "HTTPS" }
  ];
};

resource.aws_security_group.webapp = {
  name = "webapp-sg";
  vpc_id = "\${var.vpc_id}";

  # Dynamic ingress rules from variable
  dynamic.ingress = {
    for_each = "\${var.ingress_rules}";
    content = {
      from_port = "\${ingress.value.port}";
      to_port = "\${ingress.value.port}";
      protocol = "tcp";
      cidr_blocks = ["0.0.0.0/0"];
      description = "\${ingress.value.description}";
    };
  };
};
```

---

## Testing Infrastructure Changes

### Use Terraform Plan

Always review changes before applying:

```bash
cd result
terraform plan -out=tfplan

# Review the plan carefully
terraform show tfplan

# Apply if satisfied
terraform apply tfplan
```

### Use Workspaces for Testing

```bash
# Create a test workspace
terraform workspace new test

# Deploy to test workspace
terraform apply -var-file=test.tfvars

# Switch back to default
terraform workspace select default
```

### Validate Before Deploying

```bash
# Validate Terraform syntax
terraform validate

# Format Terraform files
terraform fmt -check

# Run tflint (install separately)
tflint
```

---

## Best Practices Summary

1. **Modularity**: One concern per file (IAM, SG, compute separate)
2. **Remote State**: Always use for cross-module references
3. **Variables**: Make everything configurable with sensible defaults
4. **Outputs**: Export all resource IDs and ARNs
5. **Tags**: Use consistent tagging for all resources
6. **Security**: Encrypt at rest, use IMDSv2, restrict CIDR blocks
7. **Documentation**: Add descriptions to all variables and outputs
8. **Testing**: Always `terraform plan` before `apply`
9. **State Management**: Use separate state files per service
10. **Naming**: Use consistent resource naming conventions

---

## Next Steps

- **[AWS Infrastructure Guide](./aws-infrastructure.md)** - Full infrastructure reference
- **[SOPS Secrets](../secrets-management/sops.md)** - Managing secrets with KMS
- **[Building AMIs](../../architecture/structure.md#cloud-images)** - Creating custom images

---

## External References

- [Terraform Dynamic Blocks](https://www.terraform.io/language/expressions/dynamic-blocks)
- [AWS Well-Architected](https://aws.amazon.com/architecture/well-architected/)
- [Terranix Documentation](https://terranix.org/)
