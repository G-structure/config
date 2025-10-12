# GCP Infrastructure using Terranix
{ lib, ... }:

{
  terraform = {
    required_version = ">= 1.10.0";
    required_providers = {
      google = {
        source = "hashicorp/google";
        version = "~> 5.0";
      };
    };

    backend.gcs = {
      bucket = "wikigen-terraform-state";
      prefix = "terraform/state";
      # GCS backend doesn't need use_lockfile - it has native locking built-in
    };
  };

  provider.google = {
    project = "wikigen-project"; # Replace with your project ID
    region = "us-west1";
    zone = "us-west1-b";
  };

  # Variables
  variable = {
    project_id = {
      type = "string";
      default = "wikigen-project";
      description = "GCP Project ID";
    };

    region = {
      type = "string";
      default = "us-west1";
      description = "GCP Region";
    };

    zone = {
      type = "string";
      default = "us-west1-b";
      description = "GCP Zone";
    };
  };

  # VPC Network
  resource.google_compute_network.main = {
    name = "wikigen-vpc";
    auto_create_subnetworks = false;
    routing_mode = "REGIONAL";
    project = "\${var.project_id}";
  };

  # Public Subnet
  resource.google_compute_subnetwork.public = {
    name = "wikigen-public-subnet";
    ip_cidr_range = "10.0.1.0/24";
    network = "\${google_compute_network.main.id}";
    region = "\${var.region}";
    project = "\${var.project_id}";

    private_ip_google_access = true;

    log_config = {
      aggregation_interval = "INTERVAL_5_SEC";
      flow_sampling = 0.5;
      metadata = "INCLUDE_ALL_METADATA";
    };
  };

  # Private Subnet
  resource.google_compute_subnetwork.private = {
    name = "wikigen-private-subnet";
    ip_cidr_range = "10.0.10.0/24";
    network = "\${google_compute_network.main.id}";
    region = "\${var.region}";
    project = "\${var.project_id}";

    private_ip_google_access = true;
  };

  # Cloud Router
  resource.google_compute_router.main = {
    name = "wikigen-router";
    network = "\${google_compute_network.main.id}";
    region = "\${var.region}";
    project = "\${var.project_id}";
  };

  # NAT Gateway
  resource.google_compute_router_nat.main = {
    name = "wikigen-nat";
    router = "\${google_compute_router.main.name}";
    region = "\${var.region}";
    nat_ip_allocate_option = "AUTO_ONLY";
    source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES";

    log_config = {
      enable = true;
      filter = "ERRORS_ONLY";
    };
  };

  # Firewall rules
  resource.google_compute_firewall.allow_ssh = {
    name = "wikigen-allow-ssh";
    network = "\${google_compute_network.main.name}";
    project = "\${var.project_id}";

    allow = [
      {
        protocol = "tcp";
        ports = [ "22" ];
      }
    ];

    source_ranges = [ "0.0.0.0/0" ];
    target_tags = [ "ssh-server" ];
  };

  resource.google_compute_firewall.allow_http = {
    name = "wikigen-allow-http";
    network = "\${google_compute_network.main.name}";
    project = "\${var.project_id}";

    allow = [
      {
        protocol = "tcp";
        ports = [ "80" "443" ];
      }
    ];

    source_ranges = [ "0.0.0.0/0" ];
    target_tags = [ "web-server" ];
  };

  resource.google_compute_firewall.allow_internal = {
    name = "wikigen-allow-internal";
    network = "\${google_compute_network.main.name}";
    project = "\${var.project_id}";

    allow = [
      {
        protocol = "tcp";
        ports = [ "0-65535" ];
      }
      {
        protocol = "udp";
        ports = [ "0-65535" ];
      }
      {
        protocol = "icmp";
        ports = [];
      }
    ];

    source_ranges = [ "10.0.0.0/16" ];
  };

  # Cloud Storage bucket for artifacts
  resource.google_storage_bucket.artifacts = {
    name = "wikigen-artifacts";
    location = "US";
    project = "\${var.project_id}";

    uniform_bucket_level_access = true;

    versioning = {
      enabled = true;
    };

    lifecycle_rule = [
      {
        condition = {
          age = 30;
        };
        action = {
          type = "Delete";
        };
      }
    ];
  };

  # Artifact Registry for Docker images
  resource.google_artifact_registry_repository.docker = {
    location = "\${var.region}";
    repository_id = "wikigen-docker";
    description = "Docker repository for wikigen images";
    format = "DOCKER";
    project = "\${var.project_id}";

    cleanup_policies = [
      {
        id = "keep-minimum-versions";
        action = "KEEP";
        most_recent_versions = {
          keep_count = 10;
        };
      }
    ];
  };

  # Service Account for instances
  resource.google_service_account.instance = {
    account_id = "wikigen-instance-sa";
    display_name = "Wikigen Instance Service Account";
    project = "\${var.project_id}";
  };

  # IAM roles for service account
  resource.google_project_iam_member.instance_log_writer = {
    project = "\${var.project_id}";
    role = "roles/logging.logWriter";
    member = "serviceAccount:\${google_service_account.instance.email}";
  };

  resource.google_project_iam_member.instance_metric_writer = {
    project = "\${var.project_id}";
    role = "roles/monitoring.metricWriter";
    member = "serviceAccount:\${google_service_account.instance.email}";
  };

  # Outputs
  output.network_id = {
    value = "\${google_compute_network.main.id}";
    description = "ID of the VPC network";
  };

  output.public_subnet_id = {
    value = "\${google_compute_subnetwork.public.id}";
    description = "ID of the public subnet";
  };

  output.private_subnet_id = {
    value = "\${google_compute_subnetwork.private.id}";
    description = "ID of the private subnet";
  };

  output.artifact_registry_url = {
    value = "\${var.region}-docker.pkg.dev/\${var.project_id}/\${google_artifact_registry_repository.docker.repository_id}";
    description = "URL of the Artifact Registry repository";
  };

  output.service_account_email = {
    value = "\${google_service_account.instance.email}";
    description = "Email of the instance service account";
  };
}