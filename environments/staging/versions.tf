terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-dp-stg"
    storage_account_name = "sttfstatedpstg4130"
    container_name       = "tfstate"
    key                  = "staging/shir-vm.terraform.tfstate"
    use_azuread_auth     = true
    use_oidc             = true
  }
}
