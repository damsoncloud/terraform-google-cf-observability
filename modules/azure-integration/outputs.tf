output "workload_identity_pool" {
  description = "Resource name of the Workload Identity pool of the Azure tenant, configured in the Microsoft Sentinel and Defender for Cloud connectors."
  value       = google_iam_workload_identity_pool.azure.name
}

output "perimeter_ingress_rules" {
  description = <<-EOT
  Ingress rules of the integration, used from Azure, into the VPC Service Controls perimeter, by rule title: the token exchange and the impersonation of the service
  accounts by the federated identities in the Observability project, and the access of the service accounts.
  EOT
  value = merge(
    {
      # The token exchange has no authenticated identity, so only ANY_IDENTITY matches it; the providers' attribute conditions restrict the tokens
      "Azure Workload Identity Federation token exchange" = {
        identities    = []
        identity_type = "ANY_IDENTITY"
        resources     = ["projects/${var.project_number}"]
        service       = "sts.googleapis.com"
        method        = "*"
      }
      "Azure Workload Identity Federation impersonation" = {
        identities    = ["principalSet://iam.googleapis.com/projects/${var.project_number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.azure.workload_identity_pool_id}/*"]
        identity_type = null
        resources     = ["projects/${var.project_number}"]
        service       = "iamcredentials.googleapis.com"
        method        = "*"
      }
    },
    var.sentinel ? {
      "Microsoft Sentinel" = {
        identities    = [google_service_account.sentinel[0].member]
        identity_type = null
        resources     = ["projects/${var.project_number}"]
        service       = "pubsub.googleapis.com"
        method        = "*"
      }
    } : {},
    local.defender_for_cloud ? {
      # The posture management reads the resources of every project in the perimeter, and the agentless scanning snapshots their disks
      "Microsoft Defender for Cloud" = {
        identities = concat(
          [for email in values(var.defender_for_cloud.service_accounts) : "serviceAccount:${email}"],
          [
            "serviceAccount:mdc-agentless-scanning@guardians-prod-diskscanning.iam.gserviceaccount.com",
            "serviceAccount:service-220551266886@compute-system.iam.gserviceaccount.com",
          ],
        )
        identity_type = null
        resources     = ["*"]
        service       = "*"
        method        = "*"
      }
    } : {},
  )
}
