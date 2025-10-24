# Matrix Service: Cloud-init Configuration
# Passes configuration to the declarative NixOS instance
{ lib, ... }:

{
  # Variables
  variable = {
    matrix_initial_users = {
      type = "list(object({ name = string, password = string, admin = bool }))";
      default = [];
      description = "Initial Matrix users to create (passwords should be secure!)";
    };

    matrix_initial_rooms = {
      type = "list(object({ name = string, topic = string, preset = string }))";
      default = [];
      description = "Initial Matrix rooms to create";
    };
  };

  # Cloud-init configuration data source
  data.cloudinit_config.matrix = {
    gzip = true;
    base64_encode = true;

    # Pass configuration as JSON user-data
    part = [{
      content_type = "text/cloud-config";
      content = ''
#cloud-config
write_files:
  - path: /var/lib/cloud/instance/user-data.txt
    permissions: '0600'
    owner: root:root
    content: |
      ${builtins.toJSON {
        domain = "\${var.matrix_domain}";

        # Pass initial configuration
        users = "\${var.matrix_initial_users}";
        rooms = "\${var.matrix_initial_rooms}";

        # Instance metadata
        instance_id = "\${aws_instance.matrix.id}";
        region = "\${data.aws_region.current.name}";

        # Monitoring configuration
        cloudwatch = {
          log_group = "/aws/ec2/matrix-server";
          metrics_namespace = "Matrix/Server";
        };
      }}

  # Set environment variable for domain
  - path: /etc/environment
    permissions: '0644'
    append: true
    content: |
      MATRIX_DOMAIN="${'$'}{var.matrix_domain}"

# Run commands after boot
runcmd:
  # Trigger NixOS rebuild with new domain
  - echo "MATRIX_DOMAIN=${'$'}{var.matrix_domain}" >> /etc/environment
  - source /etc/environment

  # Wait for instance to be ready
  - sleep 10

  # Trigger configuration processing
  - systemctl start cloud-init-matrix.service

  # Log the configuration
  - echo "Matrix domain configured: ${'$'}{var.matrix_domain}" | logger -t cloud-init

# Set hostname
hostname: matrix-${'$'}{var.matrix_domain}
fqdn: matrix.${'$'}{var.matrix_domain}

# Enable automatic security updates
package_update: true
package_upgrade: true
package_reboot_if_required: true

# Configure CloudWatch agent
cloudwatch:
  logs:
    logs_collected:
      files:
        collect_list:
          - file_path: "/var/log/matrix-synapse/*.log"
            log_group_name: "/aws/ec2/matrix-server"
            log_stream_name: "synapse"
          - file_path: "/var/log/nginx/*.log"
            log_group_name: "/aws/ec2/matrix-server"
            log_stream_name: "nginx"
    log_stream_name: "{instance_id}/{hostname}"
  metrics:
    namespace: "Matrix/Server"
    metrics_collected:
      cpu:
        measurement:
          - name: cpu_usage_idle
          - name: cpu_usage_iowait
        metrics_collection_interval: 60
      disk:
        measurement:
          - name: used_percent
        metrics_collection_interval: 60
        resources:
          - "/"
      mem:
        measurement:
          - name: mem_used_percent
        metrics_collection_interval: 60
      netstat:
        measurement:
          - name: tcp_established
          - name: tcp_time_wait
        metrics_collection_interval: 60
      processes:
        measurement:
          - name: running
          - name: sleeping
        metrics_collection_interval: 60
'';
    }];
  };

  # Update EC2 instance to use cloud-init
  resource.aws_instance.matrix = {
    # ... existing configuration ...

    # Use cloud-init for configuration
    user_data_base64 = "\${data.cloudinit_config.matrix.rendered}";
    user_data_replace_on_change = false;  # Don't recreate instance on user_data changes

    # Tags for monitoring
    tags = {
      Name = "matrix-homeserver";
      Service = "matrix";
      Domain = "\${var.matrix_domain}";
      Environment = "production";
      ManagedBy = "terraform";
      Monitoring = "enabled";
    };

    # Ensure CloudWatch agent is installed
    metadata_options = {
      http_endpoint = "enabled";
      http_tokens = "required";
      http_put_response_hop_limit = 1;
      instance_metadata_tags = "enabled";
    };
  };

  # Outputs for monitoring
  output.matrix_cloud_init_id = {
    value = "\${data.cloudinit_config.matrix.id}";
    description = "Cloud-init configuration ID";
  };

  output.matrix_monitoring = {
    value = {
      log_group = "/aws/ec2/matrix-server";
      metrics_namespace = "Matrix/Server";
      dashboard_url = "https://console.aws.amazon.com/cloudwatch/home?region=\${data.aws_region.current.name}#dashboards:name=matrix-\${var.matrix_domain}";
    };
    description = "CloudWatch monitoring configuration";
  };
}