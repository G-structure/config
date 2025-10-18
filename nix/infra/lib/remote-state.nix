# Helper functions for Terraform remote state references
# Simplifies cross-component dependencies in terranix modules
{ lib }:

{
  # Generate a remote state data source for a component
  # Usage: mkRemoteState { name = "network"; key = "foundation/network.tfstate"; }
  mkRemoteState = { name, key, bucket ? "wikigen-terraform-state", region ? "us-west-2" }:
    {
      data.terraform_remote_state.${name} = {
        backend = "s3";
        config = {
          inherit bucket region;
          key = key;
        };
      };
    };

  # Pre-configured remote state references for common components

  # Reference VPC and networking from foundation layer
  useFoundationNetwork = {
    data.terraform_remote_state.network = {
      backend = "s3";
      config = {
        bucket = "wikigen-terraform-state";
        key = "foundation/network.tfstate";
        region = "us-west-2";
      };
    };
  };

  # Reference DNS (Route 53) from foundation layer
  useFoundationDNS = {
    data.terraform_remote_state.dns = {
      backend = "s3";
      config = {
        bucket = "wikigen-terraform-state";
        key = "foundation/dns.tfstate";
        region = "us-west-2";
      };
    };
  };

  # Reference shared KMS keys
  useSharedKMS = {
    data.terraform_remote_state.kms = {
      backend = "s3";
      config = {
        bucket = "wikigen-terraform-state";
        key = "shared/kms.tfstate";
        region = "us-west-2";
      };
    };
  };

  # Reference shared S3 buckets (artifacts, AMIs)
  useSharedS3 = {
    data.terraform_remote_state.s3 = {
      backend = "s3";
      config = {
        bucket = "wikigen-terraform-state";
        key = "shared/s3.tfstate";
        region = "us-west-2";
      };
    };
  };

  # Helper to build VPC output references
  # Returns interpolation strings for use in resource configs
  vpcOutputs = remoteStateName: {
    vpc_id = "\${data.terraform_remote_state.${remoteStateName}.outputs.vpc_id}";
    public_subnet_ids = "\${data.terraform_remote_state.${remoteStateName}.outputs.public_subnet_ids}";
    private_subnet_ids = "\${data.terraform_remote_state.${remoteStateName}.outputs.private_subnet_ids}";
  };
}
