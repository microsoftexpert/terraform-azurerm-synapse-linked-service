# SCOPE — terraform-azurerm-synapse-linked-service

## Design intent

Creates one **linked service** on a Synapse workspace as the keystone `azurerm_synapse_linked_service` named
`this` — the connection definition that lets a pipeline, notebook or dataset reach an external system. The
module exists because **two different fields can silently overwrite the `type` argument on the way to Azure**:
`type_properties_json` is interpolated into a JSON wrapper as text and can escape it, and
`additional_properties` is merged at the top level last and wins. Both were reproduced against the provider's
own code before being written down, and both are rejected here.

## In scope

- `azurerm_synapse_linked_service` — keystone `this` (single).

## Out of scope / consumed by id

- The **Synapse workspace**, consumed by `id` and owned by `terraform-azurerm-synapse-workspace`.
- The **system being connected to** — a storage account, a Key Vault, a SQL server, a third-party SaaS
  endpoint. This module records how to reach it and creates nothing.
- 🔴 The **credential**. The secure pattern is a second linked service of type `AzureKeyVault`, referenced
  from this one's properties, so Synapse resolves the secret at run time. Nothing here provisions a secret,
  and nothing here should carry one.
- The **integration runtime**, referenced by name and owned by
  `terraform-azurerm-synapse-integration-runtime-azure` / `-self-hosted`.
- **Pipelines, datasets and notebooks**, which reference this linked service by NAME and are not managed by
  this provider at all.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `synapse_workspace_id` | `string` | `terraform-azurerm-synapse-workspace` output `id` |
| `type_properties_json` | `string` | built with `jsonencode()` from the target's own module outputs |
| `integration_runtime.name` | `string` | `terraform-azurerm-synapse-integration-runtime-azure` output `name` |

## 🔑 Required Azure RBAC Roles / Permissions

Least-privilege, at the smallest scope that works:

- **`Microsoft.Synapse/workspaces/read`** on the workspace, plus **Synapse-plane rights to manage
  artifacts** — in practice **Synapse Artifact Publisher** or **Synapse Administrator** on the workspace.
  This resource is created through the workspace's own Synapse endpoint rather than through Azure Resource
  Manager, so ARM permissions alone are not sufficient.
- **Nothing on the target system is required of the caller.** The linked service is a stored definition; the
  identity that eventually uses it is the workspace's or the one named in the properties.

> ⚠️ **Terraform must be able to REACH the workspace's Synapse endpoint.** A workspace with public network
> access disabled may not be reachable from the machine or runner performing the apply, and the failure
> reads as a network error rather than a permissions one.

> ℹ️ **Plan access is not credential access — provided the credential is not in the properties blob.** The
> provider does not mark `type_properties_json` sensitive, so anything embedded there is in plan output and
> in state in clear.

## Azure Prerequisites

- An existing **Synapse workspace**.
- The **target system**, and the correct property shape for the chosen `type`.
- A **Key Vault linked service** if the connection needs a credential, so that the secret is resolved at run
  time rather than stored here.
- An **integration runtime** if the target is not reachable from Synapse's auto-resolve runtime.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Resource ID of the linked service | review |
| `name` | Name every artifact references it by | **pipelines and datasets** |
| `synapse_workspace_id` | The workspace it belongs to | sibling modules |
| `synapse_workspace_name` | Workspace name, parsed at a fixed index | labelling |
| `resource_group_name` | Resource group, parsed at a fixed index | sibling modules |
| `type` | The type Azure recorded | **override review** |
| `type_in_configuration` | The type that was asked for | **override review** |
| `type_was_not_overridden` | True when the two agree | **override review** |
| `type_properties_keys` | Property NAMES only, sorted | connection review |
| `type_properties_key_count` | How many properties were set | connection review |
| `references_a_key_vault_linked_service` | True when a secret is resolved at run time | **security review** |
| `description` | The Studio description, or null | review |
| `annotations` | Artifact labels — not Azure tags | Studio organisation |
| `parameter_names` | Parameter NAMES only, sorted | review |
| `integration_runtime_name` | The runtime named, or null | networking review |
| `uses_the_default_integration_runtime` | True when none was named | **networking review** |
| `additional_property_names` | Extra top-level property names | **override review** |
| `type_properties_json_is_interpolated_into_a_json_wrapper` | Constant true | **design review** |
| `additional_properties_are_merged_last_and_win` | Constant true | **design review** |
| `nothing_checks_that_the_type_and_its_properties_agree` | Constant true | design rationale |
| `nothing_here_tests_the_connection` | Constant true | **operational review** |
| `is_a_data_plane_resource_behind_an_arm_shaped_id` | Constant true | design review |
| `azure_has_returned_200_for_a_failed_create` | Constant true | apply-time expectations |
| `every_parameter_is_typed_as_a_string` | Constant true | design rationale |
| `annotations_are_not_azure_resource_tags` | Constant true | tagging policy |
| `the_properties_blob_is_not_marked_sensitive` | Constant true | **security review** |
| `renaming_breaks_every_artifact_that_references_it` | Constant true | **change planning** |
| `force_new_fields` | `name`, the workspace and `type` | change planning |
| `fields_azure_returns_on_read` | Where drift is detectable at all | drift review |
| `json_key_ordering_does_not_cause_a_diff` | Constant true | drift review |
| `create_refuses_an_existing_linked_service` | Constant true | import review |
| `the_import_guard_can_be_disabled_by_a_provider_feature` | Constant true | design rationale |
| `this_resource_supports_no_azure_resource_tags` | Constant true | tagging policy |

> No secret is emitted — and `type_properties_json` is deliberately **not** echoed back, because it is the
> field most likely to contain one.

## Provider gotchas

- 🔴 **`type_properties_json` is interpolated into a JSON wrapper as TEXT**, then unmarshalled into the
  already-populated property map. A value that is not self-contained JSON escapes the wrapper and adds
  sibling keys at the top level, silently replacing `type`. Reproduced against the provider's code.
- 🔴 **`additional_properties` is merged at the top level, LAST.** Its keys overwrite `type`,
  `typeProperties`, `connectVia`, `description`, `parameters` and `annotations`. Also reproduced.
- 🔴 **Nothing checks that `type` and `type_properties_json` agree.** The type is validated against a list
  and the properties as JSON, independently.
- 🔴 **The properties blob is not marked sensitive**, so an embedded credential is in plan output and in
  state in clear.
- 🔴 **`type` has 101 case-sensitive values and ELEVEN of them differ from the constant that names them** —
  `AzureSqlDatabase` not `AzureSQLDatabase`, `AzureMySql`, `AzurePostgreSql`, `HttpServer`, `SqlServer`,
  `CosmosDbMongoDbApi`, `AmazonRdsForSqlServer` — while `AzureSqlDW`, `AzureSqlMI`, `AmazonMWS` and
  `AzureBlobFS` keep their capitals. There is no rule.
- 🔴 **Azure has returned HTTP 200 for a failed create.** The provider inspects the response body again
  afterwards specifically because of it.
- ⚠️ **`name` is validated by nothing at all** — not a pattern, not a length, not even non-empty — while
  being force-new and the string every artifact references.
- ⚠️ **Every `parameters` entry is typed as a string** and the map value is its DEFAULT; an int or bool
  parameter cannot be expressed here.
- ⚠️ **`annotations` is a LIST**, so reordering the same labels produces a diff. They are artifact labels,
  not Azure tags.
- **This is a data-plane resource** behind an ARM-shaped ID; Terraform must reach the workspace's endpoint.
- **`type_properties_json` is NOT force-new**; `name`, `synapse_workspace_id` and `type` are.
- **JSON key ordering is normalised and diff-suppressed.**
- **The import guard is real but feature-flag-wrapped**: the caller's `features {}` block can disable it.
- The provider will not initialize without a caller-side `features {}` block.

## Design decisions

- Per this module suite's standalone-module convention, the single keystone resource is named `this` and the
  Resource ID is emitted first.
- 🔴 **The 101-value `type` enum was GENERATED from the provider's own source, not transcribed**, and the
  generated list is asserted equal to the extraction. Eleven of the values differ from the constants that
  name them, so hand-typing the list would very likely have rejected legal input — and a `validation {}`
  failure blocks `terraform destroy` as well as apply.
- **The two override routes are rejected rather than reported.** This suite normally reports rather than
  refuses, and the exception is deliberate: both routes make the configuration say one thing and Azure
  receive another, with nothing in a plan to show it. A `validation {}` failure is recoverable; a linked
  service created as the wrong type, with state recording the right one, is not visible at all. The
  behaviours are ALSO emitted as constants, so a reader learns why the rejection exists.
- Per this suite's rule to **enforce what the provider documents**, `type_properties_json` must parse as a
  JSON object on its own — which is precisely the condition the injection shape fails, so one check serves
  both hygiene and safety.
- 🔴 **`type_properties_json` is deliberately NOT emitted.** It is the field most likely to hold a
  credential, and re-emitting it would copy that credential into every consuming configuration's state.
  Only the property NAMES are emitted, and only sorted; the same reasoning governs `parameter_names`, whose
  map values are defaults that may carry environment-specific data.
- **`type` is emitted twice** — as Azure recorded it and as the configuration asked — with
  `type_was_not_overridden` comparing them. That is the only way a composition can detect an override
  performed outside this module.
- **`references_a_key_vault_linked_service` matches on the property NAMES Synapse uses for a secret
  reference** rather than attempting to parse the blob's shape, which is type-specific and unpublished. It
  is a strong hint, not a proof, and its description says so.
- All argument, default, force-new and validation facts are confirmed against the live provider schema and
  the provider source at the pinned 4.x line; the two override routes were reproduced from the provider's
  own construction sequence before being documented.
