we need to give flashbotsx (an organization external to wikigen) a way to have an S3 bucket on our infrastructure which allows for log file upload / download in a secure manner.

---

Here’s the plan I came up with

Here’s the cleanest, least-privilege way to let an external user (in their own AWS account) create an S3 bucket and upload/view data only in that bucket: create a cross-account IAM role in your account that they assume. No long-lived keys are shared, and you can restrict bucket names/region and data actions tightly.

1) Create a cross-account role they can assume

Trust policy (replace <EXT_ACCT_ID> and <EXTERNAL_ID>). The external ID defends against the “confused deputy” problem.

{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::<EXT_ACCT_ID>:root" },
    "Action": "sts:AssumeRole",
    "Condition": { "StringEquals": { "sts:ExternalId": "<EXTERNAL_ID>" } }
  }]
}

2) Attach a tight permissions policy to that role

This example:
	•	lets them create buckets only with a specific prefix (e.g., partner-<anything>),
	•	forces region (example: us-east-2),
	•	requires Object Ownership = BucketOwnerEnforced at create (ACLs off; bucket owner owns all objects), and
	•	lets them list/upload/download only in those buckets.
The CreateBucket row in the S3 auth reference shows it supports resource-level permissions on bucket ARNs plus condition keys like s3:locationconstraint and s3:x-amz-object-ownership. Object Ownership behavior and defaults are documented here.

{
  "Version": "2012-10-17",
  "Statement": [
    { "Sid": "AllowCreateNamedBucketsInRegion",
      "Effect": "Allow",
      "Action": "s3:CreateBucket",
      "Resource": "arn:aws:s3:::partner-*",
      "Condition": {
        "StringEquals": { "s3:locationconstraint": "us-east-2" },
        "StringEqualsIfExists": { "s3:x-amz-object-ownership": "BucketOwnerEnforced" }
      }
    },
    { "Sid": "AllowBucketAdminBitsForOwnBuckets",
      "Effect": "Allow",
      "Action": [
        "s3:PutBucketOwnershipControls",
        "s3:PutBucketPublicAccessBlock",
        "s3:PutBucketVersioning",
        "s3:PutBucketEncryption"
      ],
      "Resource": "arn:aws:s3:::partner-*"
    },
    { "Sid": "AllowListOnOwnBuckets",
      "Effect": "Allow",
      "Action": ["s3:ListBucket"],
      "Resource": "arn:aws:s3:::partner-*"
    },
    { "Sid": "AllowObjectRWInOwnBuckets",
      "Effect": "Allow",
      "Action": [
        "s3:GetObject","s3:PutObject","s3:DeleteObject",
        "s3:AbortMultipartUpload","s3:ListBucketMultipartUploads","s3:ListParts"
      ],
      "Resource": "arn:aws:s3:::partner-*/*"
    }
  ]
}

Why these choices
	•	Bucket prefix restriction via Resource keeps them from naming arbitrary buckets (CreateBucket supports bucket ARN patterns).
	•	Object Ownership: BucketOwnerEnforced makes ACLs irrelevant and ensures your account owns every object (best practice).
	•	Optional admin bits (versioning/encryption/public access block) are there so the external can set sane defaults; you can omit any you don’t want them to manage. (CreateBucket with the ownership header requires s3:PutBucketOwnershipControls.)

3) What the external user does

Assume your role (CLI) and create/upload/list:

# Assume the role you created
aws sts assume-role \
  --role-arn arn:aws:iam::<YOUR_ACCT_ID>:role/PartnerS3Creator \
  --role-session-name partner-setup \
  --external-id <EXTERNAL_ID>
# export the returned temporary creds to env (AccessKeyId, SecretAccessKey, SessionToken)

# Create a bucket that matches the allowed pattern in the allowed region
aws s3api create-bucket \
  --bucket partner-demo-12345 \
  --region us-east-2 \
  --create-bucket-configuration LocationConstraint=us-east-2 \
  --object-ownership BucketOwnerEnforced
# (--object-ownership is supported by the CLI; setting it may require PutBucketOwnershipControls)  [oai_citation:6‡AWS Documentation](https://docs.aws.amazon.com/cli/latest/reference/s3api/create-bucket.html)

# Upload and view
aws s3 cp ./file.txt s3://partner-demo-12345/
aws s3 ls s3://partner-demo-12345/
aws s3 cp s3://partner-demo-12345/file.txt -

4) Notes & guardrails
	•	S3 bucket names are global; choose a unique prefix/pattern (e.g., partner-<yourcompany>-<env>-*). (General S3 policy mechanics here.)
	•	Keep ACLs disabled and use policies rather than ACLs; Block Public Access should remain on by default.
	•	If you ever want to share access without letting them create buckets, you can grant access to an existing bucket with a bucket policy or by using cross-account roles targeting that bucket only.

	---

Absolutely—here’s a clean, copy-pasteable way to stand this up in Terraform (HCL) and Terranix (Nix → Terraform JSON). It creates the cross-account role (with ExternalId) and attaches the tight S3 policy you described—including region/bucket-prefix fences, enforced BucketOwnerEnforced at create time, and the full multipart upload set.

⸻

Terraform (HCL)

###############################################################################
# VARIABLES
###############################################################################
variable "external_account_id" {
  description = "AWS account ID of the external partner"
  type        = string
}

variable "external_id" {
  description = "External ID the partner must present when assuming the role"
  type        = string
}

variable "bucket_prefix" {
  description = "Allowed S3 bucket name prefix (e.g., 'partner-yourco-prod-')"
  type        = string
}

variable "region" {
  description = "AWS region you want to allow for CreateBucket (e.g., us-east-2)"
  type        = string
  default     = "us-east-2"
}

###############################################################################
# TRUST POLICY (assume role + ExternalId)
###############################################################################
data "aws_iam_policy_document" "trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.external_account_id}:root"]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "partner_s3_creator" {
  name               = "PartnerS3Creator"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

###############################################################################
# PERMISSIONS POLICY (tight S3)
###############################################################################
data "aws_iam_policy_document" "partner_permissions" {
  # Require CreateBucket only for your prefix + region + BOE header
  statement {
    sid     = "AllowCreateNamedBucketsInRegionWithBOE"
    effect  = "Allow"
    actions = ["s3:CreateBucket"]
    resources = [
      "arn:aws:s3:::${var.bucket_prefix}*"
    ]

    condition {
      test     = "StringEquals"
      variable = "s3:locationconstraint"
      values   = [var.region]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-object-ownership"
      values   = ["BucketOwnerEnforced"]
    }
  }

  # Bucket admin bits you want to allow (trim to taste)
  statement {
    sid    = "AllowBucketAdminBitsForOwnBuckets"
    effect = "Allow"
    actions = [
      "s3:PutBucketOwnershipControls",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketVersioning",
      "s3:PutBucketEncryption",
      "s3:PutBucketTagging"
    ]
    resources = ["arn:aws:s3:::${var.bucket_prefix}*"]
  }

  # Bucket-level list/meta (note ListBucketMultipartUploads is bucket-scoped)
  statement {
    sid    = "AllowListAndMetaOnOwnBuckets"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:ListBucketMultipartUploads"
    ]
    resources = ["arn:aws:s3:::${var.bucket_prefix}*"]
  }

  # Object R/W including full multipart set
  statement {
    sid    = "AllowObjectRWInOwnBuckets"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",

      # multipart upload actions
      "s3:CreateMultipartUpload",
      "s3:UploadPart",
      "s3:ListParts",
      "s3:AbortMultipartUpload",
      "s3:CompleteMultipartUpload"
    ]
    resources = ["arn:aws:s3:::${var.bucket_prefix}*/*"]
  }
}

resource "aws_iam_policy" "partner_permissions" {
  name   = "PartnerS3CreatorPolicy"
  policy = data.aws_iam_policy_document.partner_permissions.json
}

resource "aws_iam_role_policy_attachment" "attach" {
  role       = aws_iam_role.partner_s3_creator.name
  policy_arn = aws_iam_policy.partner_permissions.arn
}

output "partner_role_arn" {
  value = aws_iam_role.partner_s3_creator.arn
}

Why these bits:
	•	ExternalId in the trust policy is the standard confused-deputy mitigation for cross-account role assumption.
	•	Requiring s3:locationconstraint and s3:x-amz-object-ownership via conditions fences create to your region and enforces BucketOwnerEnforced at creation.
	•	When the caller includes the x-amz-object-ownership header on CreateBucket, AWS requires s3:PutBucketOwnershipControls—hence the “admin bits” block.

⸻

Terranix (Nix → config.tf.json)

Create a config.nix like this (swap values at the top or pass via TF_VAR_*):

{ lib, ... }:

let
  # >>> Set these (or pass via TF_VARs and use "${var.foo}" refs)
  extAcctId  = "123456789012";
  externalId = "my-external-id";
  bucketPref = "partner-yourco-prod-";
  region     = "us-east-2";
in {
  terraform.required_providers.aws = {
    source  = "hashicorp/aws";
    version = ">= 5.0";
  };

  provider.aws.region = region;

  # IAM Role (trust)
  resource.aws_iam_role.PartnerS3Creator = {
    name = "PartnerS3Creator";
    assume_role_policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = "sts:AssumeRole";
        Principal = { AWS = "arn:aws:iam::${extAcctId}:root"; };
        Condition = { StringEquals = { "sts:ExternalId" = externalId; }; };
      }];
    };
  };

  # Permissions policy JSON (same statements as HCL above)
  resource.aws_iam_policy.PartnerS3CreatorPolicy = {
    name = "PartnerS3CreatorPolicy";
    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [
        {
          Sid     = "AllowCreateNamedBucketsInRegionWithBOE";
          Effect  = "Allow";
          Action  = [ "s3:CreateBucket" ];
          Resource = "arn:aws:s3:::${bucketPref}*";
          Condition = {
            StringEquals = {
              "s3:locationconstraint"      = region;
              "s3:x-amz-object-ownership"  = "BucketOwnerEnforced";
            };
          };
        }
        {
          Sid     = "AllowBucketAdminBitsForOwnBuckets";
          Effect  = "Allow";
          Action  = [
            "s3:PutBucketOwnershipControls",
            "s3:PutBucketPublicAccessBlock",
            "s3:PutBucketVersioning",
            "s3:PutBucketEncryption",
            "s3:PutBucketTagging"
          ];
          Resource = "arn:aws:s3:::${bucketPref}*";
        }
        {
          Sid     = "AllowListAndMetaOnOwnBuckets";
          Effect  = "Allow";
          Action  = [
            "s3:ListBucket",
            "s3:GetBucketLocation",
            "s3:ListBucketMultipartUploads"
          ];
          Resource = "arn:aws:s3:::${bucketPref}*";
        }
        {
          Sid     = "AllowObjectRWInOwnBuckets";
          Effect  = "Allow";
          Action  = [
            "s3:GetObject",
            "s3:PutObject",
            "s3:DeleteObject",
            "s3:CreateMultipartUpload",
            "s3:UploadPart",
            "s3:ListParts",
            "s3:AbortMultipartUpload",
            "s3:CompleteMultipartUpload"
          ];
          Resource = "arn:aws:s3:::${bucketPref}*/*";
        }
      ];
    };
  };

  resource.aws_iam_role_policy_attachment.attach = {
    role       = "\${aws_iam_role.PartnerS3Creator.name}";
    policy_arn = "\${aws_iam_policy.PartnerS3CreatorPolicy.arn}";
  };
}

Then build and apply with Terranix:

terranix config.nix > config.tf.json
terraform init   # or 'tofu init'
terraform apply

Terranix generates standard terraform.tf.json from Nix, and you run Terraform/OpenTofu exactly as usual.

⸻

Optional guardrail (deny outside your fence)

If you want a belt-and-suspenders deny, add a managed Deny policy with two statements and attach it to the role:
	•	DenyCreateBucketWrongRegionOrNoBOE:
	•	Effect: Deny, Action: s3:CreateBucket, Resource: *
	•	Conditions:
	•	StringNotEquals: { "s3:locationconstraint": "<your-region>" }
	•	StringNotEquals: { "s3:x-amz-object-ownership": "BucketOwnerEnforced" }
	•	DenyCreateBucketWrongName:
	•	Effect: Deny, Action: s3:CreateBucket, Resource: *
	•	StringNotLike: { "s3:prefix": "<bucket-prefix>*" }  ← (Or use NotResource against arn:aws:s3:::<prefix>*.)

This is optional—the Allow policy already scopes creation—but Deny can make misconfiguration more obvious. (All IAM policies follow “explicit Deny beats Allow”.) For the CreateBucket conditions and ownership header behavior, see the S3 auth reference and API docs.

⸻

Notes & gotchas
	•	If your partner sets default bucket encryption to SSE-KMS, the KMS key policy and this role will also need kms:GenerateDataKey/kms:Decrypt on that CMK. If you stick to SSE-S3, no KMS policy changes are required.
	•	The multipart actions are included because clients frequently use multipart uploads for larger files; the S3 action mapping shows which ones are bucket vs object scoped.
