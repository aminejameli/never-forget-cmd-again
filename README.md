<div align="center">

```
  ██████╗ ███████╗ ██████╗ █████╗
  ██╔══██╗██╔════╝██╔════╝██╔══██╗
  ██║  ██║█████╗  ██║     ███████║
  ██║  ██║██╔══╝  ██║     ██╔══██║
  ██████╔╝██║     ╚██████╗██║  ██║
  ╚═════╝ ╚═╝      ╚═════╝╚═╝  ╚═╝
```

# Don't Forget Commands Again

**Search, fill, and inject complex CLI commands in under 2 seconds — 100% local, zero cloud, security-hardened.**

*Created by [Amine Jameli](https://github.com/aminejameli)*

[![Version](https://img.shields.io/badge/version-2.0.0-00bcd4?style=for-the-badge)](#)
[![PowerShell](https://img.shields.io/badge/PowerShell-7.0+-5391FE?style=for-the-badge&logo=powershell&logoColor=white)](https://github.com/PowerShell/PowerShell)
[![fzf](https://img.shields.io/badge/fzf-required-2ea44f?style=for-the-badge)](https://github.com/junegunn/fzf)
[![License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)

[Quick Start](#-30-second-quick-start) •
[How It Looks](#-how-it-looks) •
[Keybindings](#-keybindings--workflows) •
[Smart Placeholders](#-smart-placeholders) •
[Security](#-security--data-protection) •
[CLI Reference](#-cli-reference)

</div>

---

## 🎯 Why DFCA?

Every developer keeps re-Googling the same `docker`, `git`, `ssh`, `kubectl`, or `netstat` one-liners.
**DFCA** turns your terminal into an instant, fuzzy-searchable command library with **direct prompt injection**, **smart placeholders**, and **built-in secret protection**.

---

## 👀 How It Looks

```text
╭───────────────────────────────────────────────────────────────────────────────────╮
│   Enter Copy │ ^X Exec │ ^E Edit │ ^D Del │ ^N New │ Esc Quit                     │
│ 🔍 DFCA > docker                                                                  │
│   4/12 ──────────────────────────────────┬─────────────────────────────────────── │
│ > [docker] Shell into container │ ...    │  ╔══════════════════════════════════╗  │
│   [docker] Follow logs │ docker ...      │  ║     DFCA — Command Preview       ║  │
│   [ssh] 🔒 Prod Bastion │ ssh ...        │  ╚══════════════════════════════════╝  │
│   [git] Undo last commit │ git ...       │                                        │
│                                          │  Category : docker                     │
│                                          │  Name     : Shell into container       │
│                                          │  Source   : snippets.yaml              │
│                                          │  Tags     : docker, exec, bash         │
│                                          │                                        │
│                                          │  ── Command ─────────────────────────  │
│                                          │  docker exec -it {{container}} /bin/sh │
╰──────────────────────────────────────────┴────────────────────────────────────────╯
```

---

## ⚡ 30-Second Quick Start

### 1. Prerequisites

| Tool | Windows | macOS | Linux (Debian/Ubuntu) |
|------|---------|-------|-----------------------|
| **PowerShell 7+** | `winget install Microsoft.PowerShell` | `brew install powershell` | `sudo apt install powershell` |
| **fzf** | `winget install junegunn.fzf` | `brew install fzf` | `sudo apt install fzf` |

### 2. Install

```powershell
git clone https://github.com/aminejameli/never-forget-cmd-again.git
cd never-forget-cmd-again
pwsh -File install.ps1 -InstallProfileHook
```

> [!TIP]
> The `-InstallProfileHook` flag enables **`Ctrl+G` prompt injection** in PowerShell (optional — you can also enable it anytime later with `dfca --init-shell`).

### 3. Use It Anywhere

Open a **new terminal** and either:
* Type **`dfca`** (or `dfca docker`) to search and copy/run a command.
* Press <kbd>Ctrl</kbd>+<kbd>G</kbd> right at your PowerShell prompt to **inject a command directly into your command line** without executing it!

---

## ⌨️ Keybindings & Workflows

Everything happens inside one unified TUI — no memorizing extra subcommands:

| Shortcut | Action | What Happens |
|----------|--------|--------------|
| <kbd>Ctrl</kbd>+<kbd>G</kbd> *(in PowerShell)* | **Prompt Inject** | Opens DFCA using your current input as query, then inserts the resolved command into your prompt |
| <kbd>Enter</kbd> *(in fzf)* | **Copy** | Resolves placeholders and copies to clipboard (auto-clears in 30s if secret) |
| <kbd>Ctrl</kbd>+<kbd>X</kbd> *(in fzf)* | **Execute** | Resolves placeholders and asks `[y/N]` before running |
| <kbd>Ctrl</kbd>+<kbd>E</kbd> *(in fzf)* | **Edit** | Opens the selected snippet's YAML pack in `$EDITOR` / VS Code |
| <kbd>Ctrl</kbd>+<kbd>D</kbd> *(in fzf)* | **Delete** | Prompts for confirmation and removes the snippet atomically |
| <kbd>Ctrl</kbd>+<kbd>N</kbd> *(in fzf)* | **New** | Launches interactive save to add a new snippet |
| <kbd>Esc</kbd> *(in fzf)* | **Cancel** | Exits cleanly |

### Everyday Shortcuts

```powershell
dfca                    # Search all snippets (sorted by frecency: most & recently used first)
dfca docker             # Pre-fill search with "docker"
dfca -cat git           # Filter to the "git" category
dfca --save-last        # Save the previous command from your shell history
dfca --save --vault     # Save a sensitive command into the encrypted vault
```

---

## 🔧 Smart Placeholders

Add dynamic tokens anywhere inside a saved command. DFCA prompts you automatically when you select it:

| Syntax | Type | Example Prompt |
|--------|------|----------------|
| `{{container}}` | **Standard** | `▸ container: my-api` |
| `{{port:8080}}` | **Default value** | `▸ port (default: 8080):` *(press Enter to accept `8080`)* |
| `{{env\|dev,staging,prod}}` | **Choice menu** | `▸ env ([1] dev  [2] staging  [3] prod) [1]:` |
| `{{secret:api_token}}` | **Secret** | `🔒 api_token (secret): ********` *(masked input, masked output, 30s clipboard auto-clear)* |

> [!NOTE]
> Any placeholder whose name contains `password`, `passwd`, `secret`, `token`, or `api_key` is **automatically** treated as a secret — even without the `secret:` prefix.

---

## 🔒 Security & Data Protection

Commands often touch production servers, tokens, and internal infrastructure. DFCA v2 is designed to keep your data safe by default:

| Protection | How It Works |
|------------|--------------|
| 🛡️ **Zero-Injection Preview** | `fzf --preview` receives **only** an integer index `{1}` via a static script (`DFCA.Preview.ps1`) reading a JSON snapshot — raw commands are never shell-expanded when hovering. |
| 🔐 **DPAPI Encrypted Vault** | Use `--vault` to store sensitive snippets in `data/secrets.yaml.enc`, encrypted with Windows DPAPI (`CurrentUser` scope) so plaintext never touches disk. |
| 🚨 **Secret Scanner** | `--save` and `--import` detect hardcoded AWS keys, GitHub tokens, Bearer tokens, inline URI credentials, and private keys — warning you to use `{{secret:...}}` or `--vault`. |
| ⏱️ **Clipboard Auto-Clear** | Commands using secret placeholders or vault entries automatically clear from the clipboard after **30 seconds** (SHA-256 verified so newer clipboard data is never erased). |
| 💾 **Atomic Writes & Backups** | All YAML edits serialize via `ConvertTo-Yaml`, validate parseability in `.tmp`, write a `.bak` backup, and atomically swap. |
| 👤 **User-Only Permissions** | `install.ps1` restricts `~/.config/dfca/data/` ACLs to your user account only (`icacls` / `chmod 700`). |

---

## 🏗️ Architecture

```mermaid
flowchart LR
    A["dfca / Ctrl+G"] --> B["bin/dfca.ps1<br/>Flag Normalizer"]
    B --> C["bin/dfca-main.ps1<br/>v2 Router"]
    C --> D["DFCA.Utils + DFCA.State<br/>YAML Packs + Vault + Frecency"]
    D --> E["DFCA.UI<br/>fzf + Keybindings"]
    E -->|index only| F["DFCA.Preview.ps1<br/>Safe JSON Preview"]
    E --> G["Smart & Secret<br/>Placeholders"]
    G --> H["Clipboard (+30s Clear)<br/>Prompt Inject / Exec"]
```

---

## 📋 CLI Reference

<details>
<summary><b>Click to expand all commands & flags</b></summary>

| Command | Description |
|---------|-------------|
| `dfca [query]` | Fuzzy-search snippets (matches name, category, command, and tags) |
| `dfca --save` | Interactive save mode |
| `dfca --save -c "cmd" -n "name"` | Inline save (optional: `-cat`, `-t`, `-d`, `--file`, `--vault`) |
| `dfca --save-last` | Pre-fill `--save` with the last command from your shell history |
| `dfca --list` | Print all saved snippets (supports `-cat <name>` and `--no-vault`) |
| `dfca --remove` | Select and delete a snippet (from any YAML pack or vault) |
| `dfca --edit` | Open `snippets.yaml` (or `--file <pack.yaml>`) in your editor |
| `dfca --import <file>` | Validate, secret-scan, and import snippets from a YAML file |
| `dfca --export <file>` | Export non-vault snippets to a clean, shareable YAML file |
| `dfca --init-shell` | Install opt-in `Ctrl+G` PSReadLine prompt injection in `$PROFILE` |
| `dfca --version` / `-v` | Show installed version (`dfca v2.0.0`) |
| `dfca --help` / `-h` | Show usage help |

</details>

<details>
<summary><b>Click to expand snippet YAML format & multi-file packs</b></summary>

Snippets live in `~/.config/dfca/data/`. DFCA automatically loads **every `*.yaml` file** in `data/`, so you can organize by pack (e.g., `snippets.yaml`, `docker.yaml`, `work.yaml`):

```yaml
- category: docker
  name: Shell into container
  command: "docker exec -it {{container}} /bin/bash"
  description: "Open an interactive bash shell inside a running container"
  tags:
    - docker
    - exec
    - bash
```

Save directly to a specific pack:
```powershell
dfca --save --file docker.yaml -c "docker system prune -af" -n "Prune Docker" -cat docker
```

</details>

<details>
<summary><b>Click to expand project structure</b></summary>

```text
~/.config/dfca/
├── bin/
│   ├── dfca.ps1             # Launcher & POSIX flag normalizer (PS5/PS7)
│   ├── dfca-main.ps1        # v2 CLI entry point & router
│   └── dfca.cmd             # Windows CMD shim
├── modules/
│   ├── DFCA.Security.psm1   # Secret scanner, ACLs, atomic YAML, DPAPI vault, clipboard timer
│   ├── DFCA.Utils.psm1      # Dependency checks & YAML/Vault loader
│   ├── DFCA.State.psm1      # Frecency usage tracking (state.json)
│   ├── DFCA.UI.psm1         # Safe fzf selector, smart placeholders, cross-platform clipboard
│   ├── DFCA.Preview.ps1     # Static, injection-safe preview renderer
│   ├── DFCA.Snippets.psm1   # CRUD, history capture, import/export
│   └── DFCA.Profile.ps1     # Opt-in Ctrl+G PSReadLine prompt injection
├── tests/
│   └── DFCA.Tests.ps1       # Automated Pester test suite
└── data/
    ├── snippets.yaml        # Your command library
    ├── secrets.yaml.enc     # Optional DPAPI encrypted vault
    └── state.json           # Local frecency stats (kept separate from YAML)
```

</details>

---

## 🧪 Testing & Contributing

Run the automated Pester test suite before submitting a PR:

```powershell
pwsh -NoProfile -Command "Invoke-Pester -Path '.\tests\DFCA.Tests.ps1'"
```

1. Fork the repository
2. Create your feature branch (`git checkout -b feat/my-feature`)
3. Run the Pester test suite
4. Open a Pull Request

---

<div align="center">

**MIT © 2026 [Amine Jameli](https://github.com/aminejameli)**

<sub>Built with ❤️ for developers who never want to forget a command again</sub>

</div>
