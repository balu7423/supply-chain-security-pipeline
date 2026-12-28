# Security notes

- No credentials are stored in this repo. CI uses the short-lived `GITHUB_TOKEN` and GitHub OIDC (keyless signing).
- Secret scanning runs on every push (gitleaks) and locally via pre-commit (`pre-commit install`).
- Never commit cloud account IDs, ARNs, tenant/subscription IDs, internal hostnames, or `.tfvars` files.
- Report issues via GitHub private vulnerability reporting.
