terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "image_uri" {
  description = "Accessible, published IOSetu image URI. Pin a verified version tag."
  type        = string
}
variable "execution_role_arn" {
  description = "Existing ECS execution role with ECR pull, CloudWatch Logs, and license secret read permissions."
  type        = string
}
variable "task_role_arn" {
  description = "Existing least-privilege application task role ARN."
  type        = string
}
variable "license_secret_arn" {
  description = "Secrets Manager secret ARN with the license key in SecretString."
  type        = string
}
variable "cpu" {
  description = "Fargate CPU units; choose a valid memory pair for the selected value."
  type        = string
  default     = "2048"
}
variable "memory" {
  description = "Fargate memory in MiB; must be valid for cpu."
  type        = string
  default     = "4096"
}
variable "log_group_name" {
  description = "Name of an existing CloudWatch log group."
  type        = string
  default     = "/ecs/iosetu"
}
variable "mode" {
  description = "IOSetu operating mode: api or pipeline."
  type        = string
  default     = "api"
  validation {
    condition     = contains(["api", "pipeline"], var.mode)
    error_message = "mode must be api or pipeline."
  }
}
variable "port" {
  description = "API or Pipeline health and metrics port."
  type        = number
  default     = 8080
  validation {
    condition     = var.port >= 1 && var.port <= 65535 && floor(var.port) == var.port
    error_message = "port must be an integer between 1 and 65535."
  }
}
variable "allow_origins" {
  description = "Comma-separated CORS allowlist for the API. The default permits all origins."
  type        = string
  default     = "*"
}
variable "tls_cert_path" {
  description = "Container path to the TLS certificate file. Supply certificate and key files through a secured mount, not variable contents."
  type        = string
  default     = ""
}
variable "tls_key_path" {
  description = "Container path to the TLS private key file. Supply certificate and key files through a secured mount, not variable contents."
  type        = string
  default     = ""
}
variable "telemetry_enabled" {
  description = "Enable IOSetu OpenTelemetry tracing."
  type        = bool
  default     = false
}
variable "otlp_endpoint" {
  description = "Optional OpenTelemetry OTLP exporter endpoint as a full http(s) URL; empty uses the exporter default."
  type        = string
  default     = ""
}
variable "pipeline_source" {
  description = "Pipeline input directory or s3:// URI; required in pipeline mode."
  type        = string
  default     = ""
}
variable "pipeline_dest" {
  description = "Pipeline output directory or s3:// URI; required in pipeline mode."
  type        = string
  default     = ""
}
variable "pipeline_error" {
  description = "Optional Pipeline error directory or s3:// URI; defaults to destination/error."
  type        = string
  default     = ""
}
variable "worker_pool_size" {
  description = "Workers per Pipeline task; null uses twice the runtime-detected CPU count, which may differ from allocated ECS vCPUs. Set explicitly for a deterministic count."
  type        = number
  default     = null
  validation {
    condition     = var.worker_pool_size == null ? true : var.worker_pool_size > 0 && floor(var.worker_pool_size) == var.worker_pool_size
    error_message = "worker_pool_size must be null or a positive integer."
  }
}
variable "worker_timeout" {
  description = "Cooperative Pipeline processing timeout, as a duration or seconds."
  type        = string
  default     = "5m"
}
variable "retry_attempts" {
  description = "Pipeline retry attempts; 0 disables retries."
  type        = number
  default     = 3
  validation {
    condition     = var.retry_attempts >= 0 && floor(var.retry_attempts) == var.retry_attempts
    error_message = "retry_attempts must be a nonnegative integer."
  }
}
variable "retry_backoff" {
  description = "Pipeline retry backoff base, as a duration or seconds."
  type        = string
  default     = "1s"
}
variable "pipeline_max_file_size" {
  description = "Maximum Pipeline input size in bytes."
  type        = number
  default     = 104857600
  validation {
    condition     = var.pipeline_max_file_size > 0 && floor(var.pipeline_max_file_size) == var.pipeline_max_file_size
    error_message = "pipeline_max_file_size must be a positive integer number of bytes."
  }
}
variable "pipeline_file_extensions" {
  description = "Comma-separated input extensions processed by Pipeline."
  type        = string
  default     = ".al3"
}
variable "pipeline_validation_policy" {
  description = "Pipeline handling for invalid files: allow or quarantine."
  type        = string
  default     = "allow"
  validation {
    condition     = contains(["allow", "quarantine"], var.pipeline_validation_policy)
    error_message = "pipeline_validation_policy must be allow or quarantine."
  }
}
variable "pipeline_enable_validation_report" {
  description = "Write Pipeline validation reports when the destination is local."
  type        = bool
  default     = false
}
variable "filename_strategy" {
  description = "Pipeline output filename strategy: checksum or preserve."
  type        = string
  default     = "checksum"
  validation {
    condition     = contains(["checksum", "preserve"], var.filename_strategy)
    error_message = "filename_strategy must be checksum or preserve."
  }
}
variable "output_format" {
  description = "Comma-separated Pipeline output formats: json, ndjson, csv, parquet."
  type        = string
  default     = "json"
}
variable "pipeline_shutdown_timeout" {
  description = "Pipeline drain timeout, as a duration or seconds."
  type        = string
  default     = "30s"
}
variable "container_stop_timeout" {
  description = "ECS container stop timeout in seconds; allow enough time for Pipeline shutdown."
  type        = number
  default     = 120
  validation {
    condition     = var.container_stop_timeout >= 2 && var.container_stop_timeout <= 120 && floor(var.container_stop_timeout) == var.container_stop_timeout
    error_message = "container_stop_timeout must be an integer between 2 and 120 seconds."
  }
}
variable "pipeline_completion_manifest" {
  description = "Enable Pipeline completion manifest recovery."
  type        = bool
  default     = false
}
variable "pipeline_identity_namespace" {
  description = "Stable Pipeline identity namespace; required when completion manifests are enabled."
  type        = string
  default     = ""
}
variable "s3_endpoint" {
  description = "Optional custom S3 endpoint; empty uses the AWS default."
  type        = string
  default     = ""
}
variable "efs_file_system_id" {
  description = "Optional EFS file system ID for persistent local Pipeline paths."
  type        = string
  default     = ""
}
variable "efs_access_point_id" {
  description = "EFS access point ID; required when efs_file_system_id is set."
  type        = string
  default     = ""
}
variable "efs_mount_path" {
  description = "Absolute container path for the optional EFS mount."
  type        = string
  default     = "/data"
}

locals {
  pipeline_environment = [
    { name = "IOSETU_PIPELINE_SOURCE", value = var.pipeline_source },
    { name = "IOSETU_PIPELINE_DEST", value = var.pipeline_dest },
    { name = "IOSETU_WORKER_TIMEOUT", value = var.worker_timeout },
    { name = "IOSETU_RETRY_ATTEMPTS", value = tostring(var.retry_attempts) },
    { name = "IOSETU_RETRY_BACKOFF", value = var.retry_backoff },
    { name = "IOSETU_PIPELINE_MAX_FILE_SIZE", value = tostring(var.pipeline_max_file_size) },
    { name = "IOSETU_PIPELINE_FILE_EXTENSIONS", value = var.pipeline_file_extensions },
    { name = "IOSETU_PIPELINE_VALIDATION_POLICY", value = var.pipeline_validation_policy },
    { name = "IOSETU_PIPELINE_ENABLE_VALIDATION_REPORT", value = tostring(var.pipeline_enable_validation_report) },
    { name = "IOSETU_FILENAME_STRATEGY", value = var.filename_strategy },
    { name = "IOSETU_OUTPUT_FORMAT", value = var.output_format },
    { name = "IOSETU_PIPELINE_SHUTDOWN_TIMEOUT", value = var.pipeline_shutdown_timeout },
    { name = "IOSETU_PIPELINE_COMPLETION_MANIFEST", value = tostring(var.pipeline_completion_manifest) },
  ]
  optional_pipeline_environment = concat(
    var.pipeline_error != "" ? [{ name = "IOSETU_PIPELINE_ERROR", value = var.pipeline_error }] : [],
    var.worker_pool_size != null ? [{ name = "IOSETU_WORKER_POOL_SIZE", value = tostring(var.worker_pool_size) }] : [],
    var.pipeline_identity_namespace != "" ? [{ name = "IOSETU_PIPELINE_IDENTITY_NAMESPACE", value = var.pipeline_identity_namespace }] : [],
    var.s3_endpoint != "" ? [{ name = "IOSETU_S3_ENDPOINT", value = var.s3_endpoint }] : [],
  )
}

resource "aws_ecs_task_definition" "iosetu_api" {
  family                   = "iosetu-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.task_role_arn

  dynamic "volume" {
    for_each = var.efs_file_system_id != "" ? [1] : []
    content {
      name = "pipeline-data"
      efs_volume_configuration {
        file_system_id     = var.efs_file_system_id
        transit_encryption = "ENABLED"
        authorization_config {
          access_point_id = var.efs_access_point_id
          iam             = "ENABLED"
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = var.mode != "pipeline" || (trimspace(var.pipeline_source) != "" && trimspace(var.pipeline_dest) != "")
      error_message = "pipeline_source and pipeline_dest are required in pipeline mode."
    }
    precondition {
      condition     = var.mode != "pipeline" || !var.pipeline_completion_manifest || trimspace(var.pipeline_identity_namespace) != ""
      error_message = "pipeline_identity_namespace is required when completion manifests are enabled."
    }
    precondition {
      condition     = (var.efs_file_system_id == "") == (var.efs_access_point_id == "") && (var.efs_file_system_id == "" || startswith(var.efs_mount_path, "/"))
      error_message = "Set both efs_file_system_id and efs_access_point_id, with an absolute efs_mount_path, or leave both IDs empty."
    }
    precondition {
      condition     = (trimspace(var.tls_cert_path) == "") == (trimspace(var.tls_key_path) == "")
      error_message = "Set both tls_cert_path and tls_key_path to mounted files, or leave both empty."
    }
  }

  container_definitions = jsonencode([
    {
      name        = "iosetu-api"
      image       = var.image_uri
      essential   = true
      stopTimeout = var.container_stop_timeout
      portMappings = [
        {
          containerPort = var.port
          protocol      = "tcp"
        },
      ]
      environment = concat(
        [
          { name = "IOSETU_MODE", value = var.mode },
          { name = "IOSETU_PORT", value = tostring(var.port) },
          { name = "IOSETU_ALLOW_ORIGINS", value = var.allow_origins },
          { name = "IOSETU_TELEMETRY_ENABLED", value = tostring(var.telemetry_enabled) },
        ],
        trimspace(var.otlp_endpoint) != "" ? [{ name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = var.otlp_endpoint }] : [],
        trimspace(var.tls_cert_path) != "" ? [
          { name = "IOSETU_TLS_CERT", value = var.tls_cert_path },
          { name = "IOSETU_TLS_KEY", value = var.tls_key_path },
        ] : [],
        var.mode == "pipeline" ? concat(local.pipeline_environment, local.optional_pipeline_environment) : [],
      )
      mountPoints = var.efs_file_system_id != "" ? [
        { sourceVolume = "pipeline-data", containerPath = var.efs_mount_path, readOnly = false },
      ] : []
      secrets = [
        {
          name      = "IOSETU_LICENSE_KEY"
          valueFrom = var.license_secret_arn
        },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = var.log_group_name
          awslogs-region        = data.aws_region.current.name
          awslogs-stream-prefix = "iosetu"
        }
      }
    },
  ])
}

data "aws_region" "current" {}

output "task_definition_arn" {
  value = aws_ecs_task_definition.iosetu_api.arn
}
