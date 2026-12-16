locals {
  perimeter_enabled = var.vpc_service_controls != null

  # Flows into the perimeter from outside it, by rule title
  perimeter_ingress_rules = !local.perimeter_enabled ? {} : merge(
    {
      "Centralised logging organisation sink" = {
        identities    = [google_logging_organization_sink.observability.writer_identity]
        identity_type = null
        resources     = ["projects/${data.google_project.observability.number}"]
        service       = "logging.googleapis.com"
        method        = "*"
      }
    },
    { for title in local.azure_integration_rule_titles : title => module.azure_integration[0].perimeter_ingress_rules[title] },
    var.drive_inventory_export == null ? {} : {
      "Google Drive inventory export" = {
        identities    = ["serviceAccount:${var.drive_inventory_export.service_account}"]
        identity_type = null
        resources     = ["projects/${data.google_project.observability.number}"]
        service       = "bigquery.googleapis.com"
        method        = "*"
      }
    },
  )

  # Flows out of the perimeter, by rule title: an organisation-level notification config, outside the perimeter, is created and updated with its
  # Pub/Sub topic in the Observability project, whose IAM policy Security Command Centre checks and grants as the caller; egress rules can target
  # neither an organisation nor Security Command Centre's methods
  perimeter_egress_rules = !local.perimeter_enabled || (var.scc_notifications == null && !try(var.azure_integration.sentinel, false)) ? {} : {
    "Security Command Centre notification configs" = {
      identities = ["serviceAccount:${var.tf_bootstrap_email}"]
      resources  = ["*"]
      operations = {
        "pubsub.googleapis.com"         = ["IAMPolicy.GetIamPolicy", "IAMPolicy.SetIamPolicy", "IAMPolicy.TestIamPermissions"]
        "securitycenter.googleapis.com" = ["*"]
      }
    }
  }

  # Known while planning, unlike the submodule's rules, as for_each requires
  azure_integration_rule_titles = var.azure_integration == null ? [] : concat(
    ["Azure Workload Identity Federation token exchange", "Azure Workload Identity Federation impersonation"],
    var.azure_integration.sentinel ? ["Microsoft Sentinel"] : [],
    var.azure_integration.defender_for_cloud != null ? ["Microsoft Defender for Cloud"] : [],
  )
}

data "google_project" "observability" {
  project_id = var.observability_project_id
}

resource "google_access_context_manager_service_perimeter_ingress_policy" "rules" {
  for_each = local.perimeter_ingress_rules

  perimeter = var.vpc_service_controls.perimeter_name
  title     = each.key

  ingress_from {
    identities    = each.value.identities
    identity_type = each.value.identity_type

    sources {
      access_level = "*"
    }
  }

  ingress_to {
    resources = each.value.resources

    operations {
      service_name = each.value.service

      dynamic "method_selectors" {
        for_each = each.value.service == "*" ? [] : [each.value.method]

        content {
          method = method_selectors.value
        }
      }
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_access_context_manager_service_perimeter_dry_run_ingress_policy" "rules" {
  for_each = local.perimeter_ingress_rules

  perimeter = var.vpc_service_controls.perimeter_name
  title     = each.key

  ingress_from {
    identities    = each.value.identities
    identity_type = each.value.identity_type

    sources {
      access_level = "*"
    }
  }

  ingress_to {
    resources = each.value.resources

    operations {
      service_name = each.value.service

      dynamic "method_selectors" {
        for_each = each.value.service == "*" ? [] : [each.value.method]

        content {
          method = method_selectors.value
        }
      }
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_access_context_manager_service_perimeter_egress_policy" "rules" {
  for_each = local.perimeter_egress_rules

  perimeter = var.vpc_service_controls.perimeter_name
  title     = each.key

  egress_from {
    identities = each.value.identities
  }

  egress_to {
    resources = each.value.resources

    dynamic "operations" {
      for_each = each.value.operations

      content {
        service_name = operations.key

        dynamic "method_selectors" {
          for_each = operations.value

          content {
            method = method_selectors.value
          }
        }
      }
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_access_context_manager_service_perimeter_dry_run_egress_policy" "rules" {
  for_each = local.perimeter_egress_rules

  perimeter = var.vpc_service_controls.perimeter_name
  title     = each.key

  egress_from {
    identities = each.value.identities
  }

  egress_to {
    resources = each.value.resources

    dynamic "operations" {
      for_each = each.value.operations

      content {
        service_name = operations.key

        dynamic "method_selectors" {
          for_each = operations.value

          content {
            method = method_selectors.value
          }
        }
      }
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}
