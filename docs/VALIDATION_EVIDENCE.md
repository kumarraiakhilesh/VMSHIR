# Staging SHIR Validation Evidence Checklist

Complete this checklist after deploying `environments/staging` to satisfy the **Definition of Done** before promoting to pre-production validation use.

- **Environment:** `staging`
- **Target Quarter:** `2026-Q3`
- **Deployment Date (UTC):** `<YYYY-MM-DD>`
- **Terraform State / Commit SHA:** `<git-commit-sha>`
- **ADF Name / SHIR Name:** `<adf-name> / <shir-name>`
- **VM Name / Private IP:** `<vm-name> / <private-ip>`

---

## Definition of Done Evidence

| # | Check | Verification Method | Evidence Location / Reference | Status |
|---|---|---|---|---|
| 1 | Staging VM provisioned, hardened & reachable only through approved paths | Verify no Public IP on NIC, Secure Boot & vTPM enabled, NSG allows RDP 3389 only from Bastion/approved CIDRs, `IaaSAntimalware` healthy | `<portal screenshot / az vm show output>` | `[ ]` |
| 2 | SHIR installed, registered & verified Online in staging ADF | `az datafactory integration-runtime get-status` shows `Online` | `<CLI JSON output / ADF Studio screenshot>` | `[ ]` |
| 3 | Network, DNS, firewall & dependency checks completed and evidenced | Inspect `C:\Logs\shir-validation-report.json` confirming DNS + TCP 443 pass for ADF, Key Vault, Storage, Monitor & Entra ID | `<attached shir-validation-report.json>` | `[ ]` |
| 4 | Access control & audit logging implemented and verified | Confirm RBAC assignments on VM/ADF/KV; run KQL queries for Security events, Key Vault `AuditEvent`, and `ADFPipelineRun` | `<KQL query screenshots / exported CSV>` | `[ ]` |
| 5 | At least one staging validation run confirms intended integration pattern | Run `pl_stg_shir_validation` (and any workload-specific test pipeline) to `Succeeded` status | `<Pipeline Run ID & output blob proof>` | `[ ]` |
| 6 | Operational support & recovery guidance documented and reviewed | Confirm `README.md` & `docs/RUNBOOK.md` reviewed with real owner DLs populated | `<PR review link>` | `[ ]` |
| 7 | All acceptance criteria met & runtime ready for pre-production validation | Final sign-off below | `<sign-off record>` | `[ ]` |

---

## Sign-Off

| Role | Name | Date | Approved |
|---|---|---|---|
| Data Platform Engineer | | | `[ ]` |
| Cloud Infrastructure Lead | | | `[ ]` |
| Security / IAM Reviewer | | | `[ ]` |
