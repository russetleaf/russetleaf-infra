# Signs in as a GitHub App, from variables the workflow sets from Secrets Manager
# (TF_VAR_github_app, the secret's JSON): the read app on pull requests and in the
# drift check, the write app in the apply environment (step 2.4 spec, decision 3)
provider "github" {
  owner = "russetleaf"

  app_auth {
    id              = var.github_app.app_id
    installation_id = var.github_app.installation_id
    pem_file        = var.github_app.private_key
  }
}
