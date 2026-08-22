###############################################################################
# Keystone -- azurerm_synapse_linked_service
#   One linked service on a Synapse workspace: the connection definition that
#   lets a pipeline, notebook or dataset reach an external system.
#
#   READ THIS FIRST.
#
#   1. `type_properties_json` IS TEXTUALLY INTERPOLATED INTO A JSON WRAPPER.
#      The provider builds the request as a formatted string of the shape
#      { "typeProperties": <your value> } and then unmarshals the result INTO
#      the property map it has already populated. A value that is not a
#      self-contained JSON object therefore escapes the wrapper and adds
#      SIBLING keys -- so a value beginning with an empty object followed by a
#      comma and a "type" key OVERWRITES the `type` argument, and the resource
#      is created as a different kind of linked service than the configuration
#      says while state records the type that was written. Verified against the
#      provider source. This module requires the value to parse as JSON ON ITS
#      OWN, which is exactly the condition that shape fails.
#
#   2. `additional_properties` IS MERGED AT THE TOP LEVEL, LAST, AND WINS.
#      Its keys are copied into the same property map AFTER `type`,
#      `description`, `parameters`, `annotations` and the integration runtime
#      have been set, so a key called `type` silently replaces the `type`
#      argument. The module rejects the reserved names.
#
#   3. THIS IS A DATA-PLANE RESOURCE. The provider talks to the workspace's own
#      Synapse endpoint rather than to Azure Resource Manager, so Terraform must
#      be able to REACH that endpoint and needs Synapse-plane rights as well as
#      ARM ones.
#
#   4. EVERY `parameters` ENTRY IS TYPED AS A STRING, AND THE VALUE IS ITS
#      DEFAULT. The provider builds each one with the string type hardcoded, so
#      an int or bool parameter cannot be expressed here at all.
#
#   5. AZURE HAS RETURNED 200 FOR A FAILED CREATE. The provider inspects the
#      response body afterwards specifically because of it, with a comment
#      pointing at the upstream issue.
#
#   6. THE SECRET BELONGS IN KEY VAULT, NOT IN `type_properties_json`. That
#      field is NOT marked sensitive by the provider, so anything embedded in
#      it appears in plan output and in state in clear.
#
#   7. THIS RESOURCE SUPPORTS NO AZURE RESOURCE TAGS. Confirmed field by field
#      against the pinned 4.x schema. The universal tail is `timeouts` only.
###############################################################################

###############################################################################
# Identity and placement
###############################################################################

variable "name" {
  description = <<-EOT
    Name of the linked service. REQUIRED and IMMUTABLE -- ForceNew.

    THE PROVIDER APPLIES NO VALIDATION TO THIS FIELD AT ALL -- not a pattern, not a length, not even a
    non-empty check -- despite the value becoming the last segment of the Resource ID and a path segment in
    the data-plane request. The checks below are this module's, not a mirror of anything.

    NAME IT FOR WHAT IT CONNECTS TO. Pipelines and datasets reference a linked service by this name, so it
    is the string that appears throughout the workspace's artifacts -- and, because the field is force-new,
    renaming one breaks every artifact that names it until they are updated too.
  EOT
  type        = string

  validation {
    condition     = length(trimspace(var.name)) > 0
    error_message = "name must not be empty or whitespace. The provider applies NO validation to this field, so an empty string would be accepted, sent, and would produce a linked service nothing can reference."
  }

  validation {
    condition     = !can(regex("/", var.name))
    error_message = "name contains a \"/\". The value becomes the last segment of this resource's Resource ID and a path segment in the data-plane request, so a slash silently changes both."
  }

  validation {
    condition     = !can(regex("[\r\n\t]", var.name))
    error_message = "name contains a line break or a tab. The provider validates this field with nothing at all, so a control character picked up from a paste would be sent verbatim."
  }
}

variable "synapse_workspace_id" {
  description = <<-EOT
    Resource ID of the Synapse workspace this linked service belongs to -- the synapse-workspace module's
    `id` output. REQUIRED and IMMUTABLE -- ForceNew.

    TERRAFORM TALKS TO THE WORKSPACE DIRECTLY. This resource is created through the workspace's own Synapse
    endpoint rather than through Azure Resource Manager, so the machine running Terraform must be able to
    reach that endpoint -- which a workspace with public network access disabled may not permit -- and the
    caller needs Synapse-plane rights in addition to ARM ones.

    THE PATTERN BELOW IS ANCHORED AT BOTH ENDS, so this module's own linked service ID and any pool ID are
    rejected.
  EOT
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft[.]Synapse/workspaces/[^/]+$", var.synapse_workspace_id))
    error_message = "synapse_workspace_id must be a full Synapse WORKSPACE Resource ID, ending .../providers/Microsoft.Synapse/workspaces/WORKSPACE. The pattern is anchored at both ends, so any child of the workspace is rejected here."
  }

  validation {
    condition     = !can(regex("/linkedServices/", var.synapse_workspace_id))
    error_message = "synapse_workspace_id contains a /linkedServices/ segment, so it is a linked service ID rather than the workspace ID. This module's own id output has that shape."
  }

  validation {
    condition     = !can(regex("/sqlPools/|/bigDataPools/", var.synapse_workspace_id))
    error_message = "synapse_workspace_id is a POOL Resource ID rather than the workspace's. Linked services belong to the WORKSPACE and are available to every pool, notebook and pipeline in it."
  }
}

###############################################################################
# What it connects to
###############################################################################

variable "type" {
  description = <<-EOT
    The kind of system this linked service connects to -- "AzureBlobStorage", "AzureKeyVault",
    "AzureSqlDatabase", "Snowflake" and so on. REQUIRED and IMMUTABLE -- ForceNew.

    THE PROVIDER ACCEPTS 101 VALUES, CASE-SENSITIVELY, and this module mirrors that list exactly. The list
    below was extracted from the provider's own source rather than transcribed, because ELEVEN of the values
    do not match the constant that names them -- the SQL ones in particular. It is "AzureSqlDatabase" and
    not "AzureSQLDatabase"; "AzureMySql" and not "AzureMySQL"; "HttpServer" and not "HTTPServer";
    "SqlServer" and not "SQLServer". Meanwhile "AzureSqlDW", "AzureSqlMI", "AmazonMWS" and "AzureBlobFS"
    keep their capitals. There is no rule to learn -- check the list.

    `type` AND `type_properties_json` MUST AGREE, AND NOTHING CHECKS THAT THEY DO. The type selects which
    shape Azure expects in the properties blob; a mismatch is refused at apply, or accepted and useless.

    IT CAN BE OVERRIDDEN BEHIND YOUR BACK by either of the two other fields -- see `type_properties_json`
    and `additional_properties`. Both routes are rejected by this module.
  EOT
  type        = string

  validation {
    condition = contains([
      "AmazonMWS", "AmazonRdsForOracle", "AmazonRdsForSqlServer", "AmazonRedshift", "AmazonS3",
      "AzureBatch", "AzureBlobFS", "AzureBlobStorage", "AzureDataExplorer", "AzureDataLakeAnalytics",
      "AzureDataLakeStore", "AzureDatabricks", "AzureDatabricksDeltaLake", "AzureFileStorage", "AzureFunction",
      "AzureKeyVault", "AzureML", "AzureMLService", "AzureMariaDB", "AzureMySql",
      "AzurePostgreSql", "AzureSqlDW", "AzureSqlDatabase", "AzureSqlMI", "AzureSearch",
      "AzureStorage", "AzureTableStorage", "Cassandra", "CommonDataServiceForApps", "Concur",
      "CosmosDb", "CosmosDbMongoDbApi", "Couchbase", "CustomDataSource", "Db2",
      "Drill", "Dynamics", "DynamicsAX", "DynamicsCrm", "Eloqua",
      "FileServer", "FtpServer", "GoogleAdWords", "GoogleBigQuery", "GoogleCloudStorage",
      "Greenplum", "HBase", "HDInsight", "HDInsightOnDemand", "HttpServer",
      "Hdfs", "Hive", "Hubspot", "Impala", "Informix",
      "Jira", "LinkedService", "Magento", "MariaDB", "Marketo",
      "MicrosoftAccess", "MongoDb", "MongoDbAtlas", "MongoDbV2", "MySql",
      "Netezza", "OData", "Odbc", "Office365", "Oracle",
      "OracleServiceCloud", "Paypal", "Phoenix", "PostgreSql", "Presto",
      "QuickBooks", "Responsys", "RestService", "SqlServer", "Salesforce",
      "SalesforceMarketingCloud", "SalesforceServiceCloud", "SapBW", "SapCloudForCustomer", "SapEcc",
      "SapHana", "SapOpenHub", "SapTable", "ServiceNow", "Sftp",
      "SharePointOnlineList", "Shopify", "Snowflake", "Spark", "Square",
      "Sybase", "Teradata", "Vertica", "Web", "Xero",
      "Zoho",
    ], var.type)
    error_message = "type must be one of the 101 values the provider accepts, case-sensitively. Note the casing: it is \"AzureSqlDatabase\" not \"AzureSQLDatabase\", \"AzureMySql\" not \"AzureMySQL\", \"AzurePostgreSql\" not \"AzurePostgreSQL\", \"HttpServer\" not \"HTTPServer\", \"SqlServer\" not \"SQLServer\" and \"CosmosDbMongoDbApi\" not \"CosmosDbMongoDbAPI\" -- while \"AzureSqlDW\", \"AzureSqlMI\", \"AmazonMWS\" and \"AzureBlobFS\" do keep their capitals. There is no rule; check the provider's documented list."
  }

  validation {
    condition     = var.type == trimspace(var.type)
    error_message = "type has leading or trailing whitespace. The provider compares the value exactly, and the failure it produces reprints the whole 101-value list rather than pointing at the padding."
  }
}

variable "type_properties_json" {
  description = <<-EOT
    The type-specific connection properties, as a JSON OBJECT. REQUIRED. Its shape is decided entirely by
    `type` -- a connection string for a storage account, a base URL for a Key Vault, a server and database
    for SQL -- and nothing in Terraform or the provider checks that the two agree.

      type_properties_json = jsonencode({
        connectionString = "DefaultEndpointsProtocol=https;AccountName=..."
      })

    USE `jsonencode()` RATHER THAN A HEREDOC. The provider normalises this value into state and suppresses
    key-ordering differences, so a hand-formatted blob will not cause spurious diffs -- but `jsonencode()`
    makes the object visible to Terraform's own type checking, which a string literal does not.

    IT IS INTERPOLATED INTO A JSON WRAPPER AS TEXT. The provider builds the request by formatting this value
    into a wrapper object and then unmarshalling that into the property map it has already filled in. A
    value that is not a self-contained JSON object escapes the wrapper and adds sibling keys at the TOP
    level -- so a value consisting of an empty object followed by a comma and a "type" key silently replaces
    the `type` argument, and the linked service is created as something other than what the configuration
    says. The check below requires the value to parse as JSON ON ITS OWN, which that shape does not.

    DO NOT PUT A SECRET IN IT. The provider does NOT mark this field sensitive, so anything embedded here
    appears in plan output and is written to state in clear. Reference a Key Vault linked service instead --
    the pattern is a second linked service of type "AzureKeyVault", named from this one's properties -- so
    that the credential is resolved by Synapse at run time and never enters Terraform.

    IT IS NOT ForceNew. Changing the properties updates the linked service in place; changing `type` does
    not.
  EOT
  type        = string

  validation {
    condition     = can(jsondecode(var.type_properties_json))
    error_message = "type_properties_json is not valid JSON on its own. That matters for more than tidiness: the provider interpolates this value TEXTUALLY into a JSON wrapper, so a fragment that only parses once embedded -- anything shaped like an empty object followed by a comma and another key -- escapes the wrapper and overwrites the top-level type. Pass a single self-contained JSON object, ideally built with jsonencode()."
  }

  validation {
    condition     = can(keys(jsondecode(var.type_properties_json)))
    error_message = "type_properties_json is not a JSON OBJECT. Azure expects an object of type-specific properties here; a list, a number or a bare string parses as JSON, is accepted by the provider, and is refused by the service."
  }

  validation {
    condition     = length(trimspace(var.type_properties_json)) > 0
    error_message = "type_properties_json must not be empty. Every linked service type requires at least one property; pass jsonencode({}) explicitly if you genuinely mean an empty object."
  }
}

###############################################################################
# Optional shape
###############################################################################

variable "description" {
  description = <<-EOT
    Free-text description of the linked service, shown in Synapse Studio. Optional; the provider checks only
    that it is non-empty when supplied.

    WORTH SETTING HERE MORE THAN MOST. A linked service is referenced by NAME throughout the workspace's
    artifacts, and the name is force-new -- so the description is the only place a change of purpose can be
    recorded without breaking every pipeline that points at it.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.description == null ? true : length(trimspace(var.description)) > 0
    error_message = "description must not be empty or whitespace when supplied -- this mirrors the provider's own check. Omit it entirely rather than passing a blank string."
  }
}

variable "integration_runtime" {
  description = <<-EOT
    The integration runtime this linked service connects through. Optional; at most one.

      integration_runtime = {
        name       = "AutoResolveIntegrationRuntime"
        parameters = { region = "eastus2" }
      }

    OMIT IT AND SYNAPSE CHOOSES. Without this block the workspace's default auto-resolve runtime is used,
    which is right for most Azure targets. Name a runtime explicitly when the target sits behind a managed
    virtual network or on a private network -- an Azure runtime bound to the managed network, or a
    self-hosted runtime for anything Azure cannot reach.

    THE RUNTIME IS REFERENCED BY NAME, AND NOTHING VERIFIES THAT IT EXISTS. A misspelled name is accepted
    here and refused, or ignored, by the service.
  EOT
  type = object({
    name       = string
    parameters = optional(map(string), {})
  })
  default = null

  validation {
    condition     = var.integration_runtime == null ? true : length(trimspace(var.integration_runtime.name)) > 0
    error_message = "integration_runtime.name must not be empty or whitespace -- this mirrors the provider's own check on that field."
  }

  validation {
    condition     = var.integration_runtime == null ? true : !startswith(var.integration_runtime.name, "/subscriptions/")
    error_message = "integration_runtime.name looks like an Azure Resource ID. An integration runtime is referenced here by its short NAME -- for example \"AutoResolveIntegrationRuntime\" -- not by a Resource ID."
  }
}

variable "parameters" {
  description = <<-EOT
    Parameters the linked service exposes, as a map of name to DEFAULT VALUE. Optional.

    EVERY PARAMETER IS TYPED AS A STRING, AND THE MAP VALUE IS ITS DEFAULT. The provider hardcodes the
    string type when building each one, so an integer, boolean or object parameter cannot be expressed
    through this resource at all -- the map's value is the default, not a type name.

    THEY ARE REFERENCED FROM `type_properties_json` with Synapse's own expression syntax, which Terraform
    knows nothing about; a parameter that no property references is simply unused, and a property that
    references a parameter which does not exist fails at run time rather than at apply.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.parameters) : length(trimspace(k)) > 0])
    error_message = "A parameter name is empty or whitespace. An unnamed parameter cannot be referenced by anything and is almost always a trailing comma in a generated map."
  }
}

variable "annotations" {
  description = <<-EOT
    Free-text labels on the linked service, shown in Synapse Studio. Optional; a LIST of strings.

    THESE ARE NOT AZURE RESOURCE TAGS. They live inside the artifact rather than on an ARM resource, so no
    Azure Policy, cost report or tag inheritance sees them, and this resource exposes no `tags` argument at
    all. They are useful for organising the Studio view and for nothing else.

    ORDER IS PRESERVED AND SIGNIFICANT TO TERRAFORM. It is a list rather than a set, so reordering the same
    labels produces a diff.
  EOT
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for a in var.annotations : length(trimspace(a)) > 0])
    error_message = "An annotation is empty or whitespace. Remove the entry rather than passing a blank string."
  }

  validation {
    condition     = length(var.annotations) == length(distinct(var.annotations))
    error_message = "annotations contains a duplicate. The provider sends the list verbatim, so a repeated label is stored and does nothing; it is almost always a merge artefact."
  }
}

variable "additional_properties" {
  description = <<-EOT
    Extra top-level properties to place on the linked service, for fields this resource does not model.
    Optional.

    THESE KEYS ARE MERGED AT THE TOP LEVEL, LAST, AND THEY WIN. The provider copies them into the same
    property map AFTER `type`, `description`, `parameters`, `annotations` and the integration runtime have
    been set, so a key named `type` silently replaces the `type` argument and a key named `description`
    replaces that. Verified against the provider source. The reserved names are rejected below -- passing
    them here would make the configuration say one thing and Azure receive another, with no error and no
    sign of it in a plan.

    IT IS FOR PROPERTIES THIS RESOURCE HAS NO ARGUMENT FOR, and nothing else. If a field already has an
    argument, use the argument.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition = alltrue([
      for k in keys(var.additional_properties) :
      !contains(["type", "typeProperties", "connectVia", "description", "parameters", "annotations"], k)
    ])
    error_message = "additional_properties contains a RESERVED key. The provider merges these entries into the request at the top level and LAST, so \"type\", \"typeProperties\", \"connectVia\", \"description\", \"parameters\" and \"annotations\" would each silently overwrite the argument of the same name -- the configuration would say one thing and Azure would receive another, with nothing in the plan to show it. Use the module's own argument instead."
  }

  validation {
    condition     = alltrue([for k in keys(var.additional_properties) : length(trimspace(k)) > 0])
    error_message = "An additional_properties key is empty or whitespace. Azure rejects an unnamed property, and a blank key is almost always a trailing comma in a generated map."
  }
}

###############################################################################
# Universal tail
#   azurerm_synapse_linked_service exposes NO `tags` argument in the pinned 4.x
#   schema -- confirmed field by field against it -- so the tail is `timeouts`
#   only. The `annotations` list is an artifact label, not a tag. Tag the
#   Synapse workspace instead. There is no `location`: a linked service is an
#   artifact inside the workspace.
###############################################################################

variable "timeouts" {
  description = <<-EOT
    Optional per-operation timeouts as Go duration strings such as "30m" or "1h30m". Leave null for the
    provider defaults, which on this resource are create 30m, read 5m, update 30m and delete 30m.

    A key not declared in this object type is silently DISCARDED by Terraform's type conversion rather than
    reported, so a misspelled key produces no error and no timeout. Check the spelling.

    `create` COVERS AN EXISTENCE CHECK, THE WRITE, A WAIT FOR COMPLETION, AND THEN AN EXTRA INSPECTION OF
    THE RESPONSE BODY -- the provider does the last of these because Azure has been observed returning HTTP
    200 for a create that in fact failed, and its source points at the upstream issue. None of these
    operations tests the connection the linked service describes.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition = alltrue([
      for v in [
        try(var.timeouts.create, null),
        try(var.timeouts.read, null),
        try(var.timeouts.update, null),
        try(var.timeouts.delete, null),
      ] : v == null ? true : (can(regex("[a-z]$", v)) && !can(regex("[[:space:]]", v)))
    ])
    error_message = "Each timeouts value must be a Go duration string ending in its unit and containing no spaces, such as \"30m\", \"90s\" or \"1h30m\". A bare number like \"30\" or a phrase like \"30 minutes\" is not a duration. This check rejects only those two shapes; the provider parses the string itself."
  }
}
