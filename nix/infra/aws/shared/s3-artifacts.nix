# AWS Shared: S3 Artifacts and Storage
# S3 buckets for AMIs, build artifacts, and ECR for container images
# Updated occasionally as needs evolve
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
      key = "shared/s3.tfstate";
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
        Layer = "shared";
      };
    };
  };

  # S3 bucket for artifacts (AMIs, build outputs)
  resource.aws_s3_bucket.artifacts = {
    bucket = "wikigen-artifacts";

    tags = {
      Name = "wikigen-artifacts";
      Purpose = "Store build artifacts and AMI images";
    };
  };

  resource.aws_s3_bucket_versioning.artifacts = {
    bucket = "\${aws_s3_bucket.artifacts.id}";
    versioning_configuration = {
      status = "Enabled";
    };
  };

  resource.aws_s3_bucket_server_side_encryption_configuration.artifacts = {
    bucket = "\${aws_s3_bucket.artifacts.id}";

    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256";
      };
    };
  };

  resource.aws_s3_bucket_public_access_block.artifacts = {
    bucket = "\${aws_s3_bucket.artifacts.id}";

    block_public_acls       = true;
    block_public_policy     = true;
    ignore_public_acls      = true;
    restrict_public_buckets = true;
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

  # ECR lifecycle policy (keep last 10 images)
  resource.aws_ecr_lifecycle_policy.app = {
    repository = "\${aws_ecr_repository.app.name}";

    policy = builtins.toJSON {
      rules = [{
        rulePriority = 1;
        description = "Keep last 10 images";
        selection = {
          tagStatus = "any";
          countType = "imageCountMoreThan";
          countNumber = 10;
        };
        action = {
          type = "expire";
        };
      }];
    };
  };

  # Outputs
  output.artifacts_bucket_name = {
    value = "\${aws_s3_bucket.artifacts.id}";
    description = "Name of the artifacts S3 bucket";
  };

  output.artifacts_bucket_arn = {
    value = "\${aws_s3_bucket.artifacts.arn}";
    description = "ARN of the artifacts S3 bucket";
  };

  output.ecr_repository_url = {
    value = "\${aws_ecr_repository.app.repository_url}";
    description = "URL of the ECR repository";
  };

  output.ecr_repository_arn = {
    value = "\${aws_ecr_repository.app.arn}";
    description = "ARN of the ECR repository";
  };
}
