# Startup

Bootstrap script for setting up development environments on macOS and Linux.

## Quick Start

Clone the repository and run the script locally. Do not pipe it into a shell from `main`.

```bash
git clone https://github.com/blubblub/startup.git
cd startup
./startup.sh
```

## What it does

- Installs **Git** (via Xcode CLT on macOS, package managers on Linux)
- Installs **Docker** (Docker Desktop on macOS, Docker Engine on Linux)
- Optionally clones a repository and runs its install script

Homebrew, Docker, Oh My Zsh, and nvm installers are downloaded from pinned commits and checked with SHA-256 before they run.

## Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `REPO_URL` | Git repository to clone | (prompts if not set) |
| `INSTALL_DIR` | Target directory for cloned repo | `$HOME/project` |
| `BRANCH` | Branch to checkout | `main` |

## Examples

```bash
# Interactive mode (prompts for repo URL)
./startup.sh

# Clone a specific repository
REPO_URL="git@github.com:org/repo.git" ./startup.sh

# Full customization
REPO_URL="git@github.com:org/repo.git" \
  INSTALL_DIR="$HOME/myproject" \
  BRANCH="develop" \
  ./startup.sh
```

## License

MIT
