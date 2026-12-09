locals {
  # A renamed identity is a new one, replacing every role assignment and
  # federated credential on it.
  names = {
    user_assigned_identity = {
      for key in keys(var.state_consumers) :
      key => substr("uai-${key}-deploy-${local.state_environment}", 0, 128)
    }
  }
}
