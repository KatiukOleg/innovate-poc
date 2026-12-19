---
paths:
  - "**/*.tf"
  - "**/*.tfvars"
  - "**/*.hcl"
---

# Terraform Standards

- Use descriptive resource and variable names.
- Prefer for_each for independently identified resources.
- Avoid hardcoded environment-specific values.
- Define variable types and descriptions.
- Mark sensitive outputs appropriately.
- Verify resource arguments against provider versions.
- Review resource replacement risks.
- Use moved blocks for supported resource refactoring.
- Never execute apply, destroy or state mutations.