# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What this repo is

`devops-toolbox` is a personal collection of small, **self-contained** DevOps scripts
for AWS, Kubernetes, Terraform and GitHub Actions. Each tool is a folder that bundles its
script, its README and its tests, so it can be copied, moved or deleted on its own.

This is a **public** repository. Treat everything committed as if a stranger will read it.

## Repository layout

```
devops-toolbox/
├── docs/              # only what applies to EVERY tool (getting-started, conventions, adding-a-tool)
├── templates/tool/    # the starting point for a new tool (copy it)
├── aws/<tool>/        # a tool folder: README.md, <tool>.sh, tests/{*.bats,mock/}
├── kubernetes/        # created only when its first tool exists
├── terraform/
└── github-actions/
```

### Structure rules — follow these, don't "tidy" around them

- **Keep tools self-contained.** A tool's docs and tests live inside the tool's folder,
  never in `docs/`. `docs/` is only for things true of every tool.
- **No empty folders in advance.** Create `kubernetes/`, `terraform/`, etc. only when a
  real script goes in. Git doesn't track empty dirs anyway.
- **No shared `lib/` yet.** Copy-pasting a runnable script is intentional. Only extract
  shared code into `lib/` once **three** scripts repeat the same thing — and ask first.
- Start a new tool by copying `templates/tool/` (or `make new-tool NAME=...`), not from scratch.

## Script conventions — every script MUST

- Be **read-only by default.** Anything that creates, modifies or deletes a resource is
  gated behind an explicit `--apply` flag. If you add a mutating action, it is off unless
  `--apply` is passed, and the script says what it *would* do otherwise (dry-run).
- Support `--help` and `--profile`.
- Begin with `set -uo pipefail`.
- Stay **bash 3.2 compatible** so it runs on stock macOS. No `declare -A` associative
  arrays, no `${var^^}`, no `mapfile`/`readarray`, no `|&`.
- Pass `shellcheck` with no warnings.
- Be formatted with `shfmt`.

## Tests

- Tests are written in **bats** and run against a **fake CLI** — a stub `aws` (or `kubectl`,
  etc.) in the tool's `tests/mock/` that prints canned sample output. Tests must run in CI
  **without any cloud credentials**. Never write a test that hits a real account.
- When you change a script, update or add bats tests in the same tool folder.

## Each tool's README must contain

1. **Purpose** — one sentence.
2. What it checks or does.
3. Whether it is **read-only or changes things**, stated plainly.
4. Prerequisites — CLI version and the **exact IAM permissions** it needs.
5. Usage and options, copied from `--help`.
6. Sample output.
7. Limitations and a changelog.

## Safety & secrets — non-negotiable

- **Never commit real secrets or account data.** Redact sample output: use placeholders
  like `123456789012` for account IDs, `my-bucket`, `AKIAEXAMPLE…`, etc. — never a real
  account ID, bucket name, ARN or access key.
- `gitleaks` runs in pre-commit and CI. Don't disable or bypass it.
- Don't add a mutating code path without an `--apply` gate and a dry-run default.
- Don't hardcode a region, profile or account; take them as flags/args.

## Working style here

- When adding or editing a tool, keep the change inside that tool's folder plus its README
  row in the root `README.md` and the area `README.md`.
- Run `make lint` and `make test` before considering a change done.
- Prefer small, runnable, copy-pasteable scripts over cleverness and abstraction.
- Ask before: extracting a shared `lib/`, adding a mutating action, or creating a new
  top-level area folder.
