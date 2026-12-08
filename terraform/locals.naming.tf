locals {
  # Resource names, written out rather than taken from the archived
  # Azure/naming/azurerm registry module. Each is that module's formula
  # (0.4.4, no prefix, suffix [<consumer>, "deploy", <environment>]):
  # `uai-<consumer>-deploy-<environment>`, cut to the identity's 128-character
  # limit, so every name is byte-identical to the one the module gave. The
  # suffix always has non-empty parts, so nothing needs the module's
  # `compact`, and the module doesn't lowercase this type. Nothing used the
  # module's random `name_unique`.
  #
  # Consumers get the identity's client ID, not its name, but a renamed
  # identity is a new one: replaced along with every role assignment and
  # federated credential on it.
  names = {
    user_assigned_identity = {
      for key in keys(var.state_consumers) :
      key => substr("uai-${key}-deploy-${local.state_environment}", 0, 128)
    }
  }
}
