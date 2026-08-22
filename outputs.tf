###############################################################################
# Outputs -- azurerm_synapse_linked_service
#
#   The Resource ID first, then the workspace parsed out of it, then what the
#   linked service actually connects to, then the facts a plan cannot show --
#   of which the first two are the ways the `type` argument can be overridden
#   without anything appearing in the plan.
#
#   No secret is emitted. Nor is `type_properties_json` echoed back: it is the
#   field most likely to contain a credential, and re-emitting it would copy
#   that credential into every consuming configuration's state as well.
###############################################################################

output "id" {
  description = "Resource ID of the linked service. Emitted first. Shape: /subscriptions/SUB/resourceGroups/RG/providers/Microsoft.Synapse/workspaces/WORKSPACE/linkedServices/NAME. Note that the object it addresses is a data-plane artifact -- the provider builds this ARM-shaped ID for state and reaches the resource through the workspace's own Synapse endpoint."
  value       = azurerm_synapse_linked_service.this.id
}

output "name" {
  description = "Name of the linked service, as Azure holds it. This is the string every pipeline, dataset and notebook in the workspace uses to reference it -- and it is force-new, so renaming breaks each of those references until they are updated too."
  value       = azurerm_synapse_linked_service.this.name
}

output "synapse_workspace_id" {
  description = "Resource ID of the workspace this linked service belongs to, as Azure holds it. A linked service is workspace-scoped: every pool, pipeline and notebook in the workspace can use it."
  value       = azurerm_synapse_linked_service.this.synapse_workspace_id
}

output "synapse_workspace_name" {
  description = "Name of the Synapse workspace, read at a fixed index of this resource's ID."
  value       = element(split("/", azurerm_synapse_linked_service.this.id), 8)
}

output "resource_group_name" {
  description = "Resource group holding the workspace, read at a fixed index of this resource's ID."
  value       = element(split("/", azurerm_synapse_linked_service.this.id), 4)
}

###############################################################################
# What it connects to
###############################################################################

output "type" {
  description = "The kind of system this linked service connects to, as Azure holds it -- one of the 101 values the provider accepts, case-sensitively. Read it back rather than trusting the configuration: two other fields can override it on the way to Azure, and this attribute is what the service actually recorded."
  value       = azurerm_synapse_linked_service.this.type
}

output "type_in_configuration" {
  description = "The `type` exactly as it was passed in. Emitted beside `type` deliberately: `type_properties_json` and `additional_properties` can each replace the type on the way to Azure, and comparing these two is the only way a composition can notice that it happened. This module rejects both routes, so the two should always agree -- an inequality means something outside this module wrote the resource."
  value       = var.type
}

output "type_was_not_overridden" {
  description = "True when the type Azure recorded matches the type the configuration asked for. It should always be true through this module, which rejects both override routes; a false is evidence that the linked service was written by something else -- an earlier configuration, a Studio edit, or a provider feature toggle that let a create overwrite an existing artifact."
  value       = azurerm_synapse_linked_service.this.type == var.type
}

output "type_properties_keys" {
  description = "The top-level property NAMES from `type_properties_json`, sorted -- the keys only, never the values. Emitted so a composition can assert that a connection was configured the expected way (that a storage linked service carries a connectionString, say) without any property VALUE entering another configuration's state."
  value       = sort(keys(jsondecode(var.type_properties_json)))
}

output "type_properties_key_count" {
  description = "How many top-level properties the connection definition carries, taken from the configuration so that it is known at plan time."
  value       = length(keys(jsondecode(var.type_properties_json)))
}

output "references_a_key_vault_linked_service" {
  description = "True when the connection properties reference another linked service -- the shape Synapse uses to resolve a credential from Key Vault at run time rather than storing it here. This is the pattern to prefer: a false on a linked service that plainly needs a credential means the credential is either embedded in this configuration or absent."
  value       = can(regex("\"store\"|\"linkedServiceName\"|\"secretName\"", var.type_properties_json))
}

output "description" {
  description = "The description shown in Synapse Studio, or null when none was supplied."
  value       = azurerm_synapse_linked_service.this.description
}

output "annotations" {
  description = "The artifact labels on this linked service, as Azure holds them. These are NOT Azure resource tags: they live inside the artifact, so no Azure Policy, cost report or tag-inheritance rule sees them."
  value       = azurerm_synapse_linked_service.this.annotations
}

output "parameter_names" {
  description = "Names of the parameters this linked service exposes, sorted -- the names only. The map's VALUES are the parameters' DEFAULTS and may carry environment-specific data, so they are deliberately not re-emitted."
  value       = sort(keys(var.parameters))
}

output "integration_runtime_name" {
  description = "Name of the integration runtime this linked service connects through, or null when none was named and Synapse's auto-resolve runtime is used. Nothing verifies that a named runtime exists."
  value       = try(var.integration_runtime.name, null)
}

output "uses_the_default_integration_runtime" {
  description = "True when no integration runtime was named, so Synapse uses its auto-resolve runtime. That is right for most Azure targets -- and wrong whenever the target sits behind a managed virtual network or on a private network, where an explicit runtime is what makes the connection possible at all."
  value       = var.integration_runtime == null
}

output "additional_property_names" {
  description = "Names of any extra top-level properties supplied, sorted. Empty for the ordinary case. Every name here is merged into the request at the top level and LAST, so this list is worth reading in a review even though the module rejects the names that would overwrite an argument."
  value       = sort(keys(var.additional_properties))
}

###############################################################################
# Facts that are consequential, invisible in state, and inferable from nothing
# else. Each was confirmed against the provider source at the pinned 4.x line,
# and the two override routes were reproduced before being written down.
###############################################################################

output "type_properties_json_is_interpolated_into_a_json_wrapper" {
  description = "Always true, and the subtlest defect in this resource. The provider builds the request by formatting this field's raw text into a wrapper object and then unmarshalling the result into the property map it has already populated -- so a value that is not self-contained JSON escapes the wrapper and adds SIBLING keys at the top level, silently replacing the type argument. This module requires the value to parse as JSON on its own, which is exactly the condition such a fragment fails."
  value       = true
}

output "additional_properties_are_merged_last_and_win" {
  description = "Always true. The provider copies every entry of additional_properties into the top-level property map AFTER type, description, parameters, annotations and the integration runtime have been set, so a key of the same name replaces the argument rather than supplementing it. This module rejects the six reserved names for that reason; nothing in the provider or in a plan would show the substitution."
  value       = true
}

output "nothing_checks_that_the_type_and_its_properties_agree" {
  description = "Always true. `type` selects which shape Azure expects in the properties blob, and no check anywhere compares them: the provider validates the type against a list and the properties as JSON, independently. A mismatch is refused by the service at apply -- or accepted, stored, and useless."
  value       = true
}

output "nothing_here_tests_the_connection" {
  description = "Always true. Creating a linked service records a connection definition; it does not open the connection, authenticate, or verify that the target exists. A linked service pointing at a deleted storage account, with a revoked credential, applies cleanly and in the usual time. The failure appears when a pipeline runs."
  value       = true
}

output "is_a_data_plane_resource_behind_an_arm_shaped_id" {
  description = "Always true. The provider builds a client against the workspace's own Synapse endpoint rather than against Azure Resource Manager and constructs the ARM-shaped Resource ID for state. Terraform must therefore be able to REACH that endpoint -- which a workspace with public network access disabled may not permit, failing as a connectivity error rather than a permissions one -- and the caller needs Synapse-plane rights as well as ARM ones."
  value       = true
}

output "azure_has_returned_200_for_a_failed_create" {
  description = "Always true, and the provider works around it. After waiting for the write to complete it inspects the response body again, because the service has been observed reporting HTTP 200 for a create that in fact failed; the provider's source names the upstream issue. The practical consequence is that this resource's apply can fail AFTER the operation appeared to succeed, which is the opposite of the usual surprise."
  value       = true
}

output "every_parameter_is_typed_as_a_string" {
  description = "Always true. The provider constructs each parameter with the string type hardcoded and the map's value as its DEFAULT, so an integer, boolean or object parameter cannot be expressed through this resource at all. A caller needing one must set it outside Terraform."
  value       = true
}

output "annotations_are_not_azure_resource_tags" {
  description = "Always true. Annotations are labels inside the artifact, visible in Synapse Studio and nowhere else -- no Azure Policy evaluates them, no cost report groups by them, and no tag-inheritance rule reaches them. This resource exposes no `tags` argument at all."
  value       = true
}

output "the_properties_blob_is_not_marked_sensitive" {
  description = "Always true, and it is why this module does not echo `type_properties_json` back. The provider does not mark that field sensitive, so any credential embedded in it appears in plan output and is written to state in clear -- and re-emitting it as an output would copy it into every consuming configuration's state as well. Reference a Key Vault linked service instead, so the secret is resolved by Synapse at run time and never enters Terraform. Note also that `sensitive = true` would only redact plan output; it does not encrypt state."
  value       = true
}

output "renaming_breaks_every_artifact_that_references_it" {
  description = "Always true. Pipelines, datasets and notebooks reference a linked service by NAME, and `name` is force-new -- so a rename destroys the old artifact and creates a new one, leaving every reference pointing at something that no longer exists. Terraform will report the rename as a clean replacement; the workspace's artifacts will not."
  value       = true
}

output "force_new_fields" {
  description = "Arguments that force replacement, verified against the provider source at the pinned 4.x line. `type_properties_json` is deliberately NOT among them: the connection details update in place, which is what makes rotating an endpoint cheap and changing the kind of system expensive."
  value       = ["name", "synapse_workspace_id", "type"]
}

output "fields_azure_returns_on_read" {
  description = "The fields the provider repopulates from Azure on every read, so these are the only ones in which drift is detectable at all. `type` and the properties blob genuinely come back from the service -- which is what makes type_was_not_overridden meaningful -- while `name` and the workspace ID are re-derived from the state's Resource ID."
  value       = ["name", "synapse_workspace_id", "type", "type_properties_json", "description", "annotations", "parameters", "integration_runtime", "additional_properties"]
}

output "json_key_ordering_does_not_cause_a_diff" {
  description = "Always true. The provider normalises the properties blob into state and suppresses key-ordering differences, so a reformatted or reordered JSON object does not appear as a change. Using jsonencode() rather than a heredoc is still worth it -- it puts the object under Terraform's own type checking, which a string literal escapes entirely."
  value       = true
}

output "create_refuses_an_existing_linked_service" {
  description = "Always true. The create path performs a real existence check against the data plane and fails with an import error rather than overwriting a linked service of the same name that is already there."
  value       = true
}

output "the_import_guard_can_be_disabled_by_a_provider_feature" {
  description = "Always true. The existence check above is wrapped in a provider-level feature toggle that permits overwriting existing resources on create. The toggle lives in the CALLER's provider configuration, not in this module, so the protection is only as strong as the root module's provider block -- and a module cannot see, set, or report the setting in force."
  value       = true
}

output "this_resource_supports_no_azure_resource_tags" {
  description = "Always true. The pinned 4.x schema exposes no `tags` argument on this resource -- confirmed field by field -- so a tagging policy cannot reach it, and `annotations` is not a substitute. Tag the Synapse workspace instead; synapse_workspace_id above is emitted for exactly that."
  value       = true
}
