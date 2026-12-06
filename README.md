# devops-toolbox

A personal collection of small, self-contained DevOps scripts for day-to-day work
with AWS, Kubernetes, Terraform and GitHub Actions.

Every tool lives in its own folder with its own README and tests. You can copy, move
or delete a tool's folder and its docs and tests go with it. Scripts are **read-only by
default** — anything that changes a resource requires an explicit `--apply` flag.

## Tools

| Tool | Area | What it does | Read-only |
|------|------|--------------|-----------|
| [aws/cost-audit/](aws/cost-audit/) | AWS | Multi-region inventory of cost-bearing resources; flags customer-managed KMS keys and prints (never runs) cleanup commands | ✅ |

_Add a row here whenever a new tool lands._

## Quick start

```sh
# Clone
git clone https://github.com/7rouz/devops-toolbox.git
cd devops-toolbox

# Run a tool (every tool supports --help and --profile)
./aws/cost-audit/aws-cost-audit.sh --help
./aws/cost-audit/aws-cost-audit.sh --profile my-readonly-profile
```

See [docs/getting-started.md](docs/getting-started.md) for prerequisites, AWS CLI
profile setup and the recommended read-only IAM role.

## Conventions

Every script in this repo follows the same rules:

- **Read-only by default.** Anything that changes resources needs an explicit `--apply` flag.
- Supports `--help` and `--profile`.
- Starts with `set -uo pipefail` and stays compatible with **bash 3.2** (so it runs on macOS).
- Passes `shellcheck`.

Full details in [docs/conventions.md](docs/conventions.md).

## Repository layout

```
devops-toolbox/
├── docs/              # only topics that apply to every tool
├── templates/tool/    # copy this folder to start a new tool
├── aws/               # AWS tools, one folder each
├── kubernetes/        # added when its first tool exists
├── terraform/
└── github-actions/
```

Folders for areas without a tool yet (kubernetes, terraform, …) are **not** created in
advance — they appear with their first script.

## Adding a tool

```sh
make new-tool NAME=my-tool
```

Then follow [docs/adding-a-tool.md](docs/adding-a-tool.md). Tests use a fake CLI (e.g. a
stub `aws` in `tests/mock/`), so `make test` runs in CI without cloud credentials.

## Development

```sh
make lint   # shellcheck + shfmt + markdownlint
make test   # bats tests for every tool
```

A [pre-commit](https://pre-commit.com/) config runs shellcheck, shfmt, markdownlint and
gitleaks on every commit; CI runs the same checks on every push and PR.

## License

See [LICENSE](LICENSE).
