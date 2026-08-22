###############################################################################
# terraform-azurerm-synapse-linked-service
#   One linked service on a Synapse workspace.
#
#   A thin, total renderer. The one shape decision is that `integration_runtime`
#   is rendered as a dynamic block over an optional object, so omitting it sends
#   no block at all -- which is what "let Synapse choose the auto-resolve
#   runtime" looks like on the wire.
#
#   Nothing here tests the connection this linked service describes, and
#   nothing here checks that `type` and `type_properties_json` agree.
###############################################################################

resource "azurerm_synapse_linked_service" "this" {
  name = var.name

  synapse_workspace_id = var.synapse_workspace_id

  type                 = var.type
  type_properties_json = var.type_properties_json

  description = var.description

  parameters            = var.parameters
  annotations           = var.annotations
  additional_properties = var.additional_properties

  dynamic "integration_runtime" {
    for_each = var.integration_runtime != null ? [var.integration_runtime] : []
    content {
      name       = integration_runtime.value.name
      parameters = integration_runtime.value.parameters
    }
  }

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      read   = timeouts.value.read
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }
}
