# Cross-Account Access: Flashbotsx S3 Bucket Creator
# Implements cross-account IAM role allowing flashbotsx to create and manage
# S3 buckets with specific prefix in your AWS account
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
      key = "services/partners/main.tfstate";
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
        Layer = "services";
      };
    };
  };

  # Variables
  variable = {
    flashbotsx_account_id = {
      type = "string";
      default = "545009857598";
      description = "AWS account ID of flashbotsx organization";
    };

    flashbotsx_external_id = {
      type = "string";
      description = "External ID for cross-account assume role (prevents confused deputy attacks)";
      sensitive = true;
    };

    flashbotsx_bucket_prefix = {
      type = "string";
      default = "partner-flashbotsx-";
      description = "Allowed S3 bucket name prefix for flashbotsx";
    };

    allowed_region = {
      type = "string";
      default = "us-west-2";
      description = "AWS region where flashbotsx can create buckets";
    };
  };

  # Cross-account IAM role with ExternalID
  resource.aws_iam_role.flashbotsx_s3_creator = {
    name = "FlashbotsXS3Creator";
    description = "Cross-account role for flashbotsx to create and manage S3 buckets";

    assume_role_policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = "sts:AssumeRole";
        Principal = {
          AWS = "arn:aws:iam::\${var.flashbotsx_account_id}:root";
        };
        Condition = {
          StringEquals = {
            "sts:ExternalId" = "\${var.flashbotsx_external_id}";
          };
        };
      }];
    };

    tags = {
      Name = "flashbotsx-s3-creator";
      Partner = "flashbotsx";
      Purpose = "cross-account-s3-access";
    };
  };

  # Tight S3 permissions policy
  resource.aws_iam_policy.flashbotsx_s3_policy = {
    name = "FlashbotsXS3Policy";
    description = "Restricted S3 access for flashbotsx buckets";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [
        # Allow bucket creation with prefix + region + BucketOwnerEnforced
        {
          Sid = "AllowCreateNamedBucketsInRegionWithBOE";
          Effect = "Allow";
          Action = ["s3:CreateBucket"];
          Resource = "arn:aws:s3:::\${var.flashbotsx_bucket_prefix}*";
          Condition = {
            StringEquals = {
              "s3:locationconstraint" = "\${var.allowed_region}";
              "s3:x-amz-object-ownership" = "BucketOwnerEnforced";
            };
          };
        }
        # Bucket admin operations (encryption, versioning, ownership)
        {
          Sid = "AllowBucketAdminBitsForOwnBuckets";
          Effect = "Allow";
          Action = [
            "s3:PutBucketOwnershipControls"
            "s3:PutBucketPublicAccessBlock"
            "s3:PutBucketVersioning"
            "s3:PutBucketEncryption"
            "s3:PutBucketTagging"
          ];
          Resource = "arn:aws:s3:::\${var.flashbotsx_bucket_prefix}*";
        }
        # Bucket listing and metadata
        {
          Sid = "AllowListAndMetaOnOwnBuckets";
          Effect = "Allow";
          Action = [
            "s3:ListBucket"
            "s3:GetBucketLocation"
            "s3:ListBucketMultipartUploads"
          ];
          Resource = "arn:aws:s3:::\${var.flashbotsx_bucket_prefix}*";
        }
        # Object operations including multipart upload
        {
          Sid = "AllowObjectRWInOwnBuckets";
          Effect = "Allow";
          Action = [
            "s3:GetObject"
            "s3:PutObject"
            "s3:DeleteObject"
            "s3:CreateMultipartUpload"
            "s3:UploadPart"
            "s3:ListParts"
            "s3:AbortMultipartUpload"
            "s3:CompleteMultipartUpload"
          ];
          Resource = "arn:aws:s3:::\${var.flashbotsx_bucket_prefix}*/*";
        }
      ];
    };
  };

  # Attach policy to role
  resource.aws_iam_role_policy_attachment.flashbotsx_attach = {
    role = "\${aws_iam_role.flashbotsx_s3_creator.name}";
    policy_arn = "\${aws_iam_policy.flashbotsx_s3_policy.arn}";
  };

  # Outputs
  output.flashbotsx_role_arn = {
    value = "\${aws_iam_role.flashbotsx_s3_creator.arn}";
    description = "ARN of the cross-account role for flashbotsx";
  };

  output.flashbotsx_bucket_prefix = {
    value = "\${var.flashbotsx_bucket_prefix}";
    description = "Allowed S3 bucket prefix for flashbotsx";
  };

  output.flashbotsx_assume_role_command = {
    value = "aws sts assume-role --role-arn \${aws_iam_role.flashbotsx_s3_creator.arn} --role-session-name flashbotsx-session --external-id <EXTERNAL_ID>";
    description = "Command for flashbotsx to assume the role";
  };
}
