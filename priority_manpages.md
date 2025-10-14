# Priority Man Pages for Your ExplainShell Instance

## Top Priority Sources (Based on Your System)

### 1. Modern CLI Tool Replacements You Use
These are installed and actively replace traditional Unix tools:
- **eza** - Modern `ls` replacement with git integration
- **bat** - Better `cat` with syntax highlighting  
- **fd** - Fast and user-friendly `find` alternative
- **ripgrep (rg)** - Ultra-fast `grep` replacement

### 2. Shell & Terminal Enhancements
Tools that enhance your shell experience:
- **starship** - Your cross-shell prompt
- **atuin** - Shell history database and sync
- **fzf** - Fuzzy finder for command-line
- **tmux** - Terminal multiplexer

### 3. Development Tools
Critical for your development workflow:
- **gh** - GitHub CLI for PR/issue management
- **cargo** - Rust package manager
- **bun** - JavaScript runtime & package manager
- **wp** - WordPress CLI (wp-cli)
- **brew** - Homebrew package manager
- **composer** - PHP dependency manager

### 4. Data Processing & System Tools
- **jq** - JSON processor
- **cloudflared** - Cloudflare Tunnel client
- **caddy** - Modern web server
- **ruff** - Python linter and formatter

### 5. Database CLIs
- **mysql** - MySQL client
- **cypher-shell** - Neo4j query interface

## Quick Start Commands

### Test the collection script first:
```bash
# Do a dry run to see what would be collected
./collect_and_process_manpages.sh
```

### For immediate value, manually add these priority tools:
```bash
# Start your docker containers
docker-compose up -d

# Add modern CLI tools
for tool in eza bat fd rg; do
    man_path=$(man -w $tool)
    docker cp "$man_path" explainshell-web-1:/tmp/
    docker-compose exec -T web bash -c "PYTHONPATH=. python explainshell/manager.py /tmp/$(basename $man_path)"
done

# Add shell tools
for tool in starship atuin fzf tmux; do
    man_path=$(man -w $tool)
    docker cp "$man_path" explainshell-web-1:/tmp/
    docker-compose exec -T web bash -c "PYTHONPATH=. python explainshell/manager.py /tmp/$(basename $man_path)"
done

# Add dev tools
for tool in gh cargo bun wp brew; do
    man_path=$(man -w $tool)
    docker cp "$man_path" explainshell-web-1:/tmp/
    docker-compose exec -T web bash -c "PYTHONPATH=. python explainshell/manager.py /tmp/$(basename $man_path)"
done
```

## Man Page Locations on Your M-Series Mac

Primary locations where your tools' man pages are stored:
1. `/opt/homebrew/share/man/` - Homebrew packages (ARM64)
2. `/usr/share/man/` - macOS system tools
3. `/opt/miniconda3/share/man/` - Python/Conda tools
4. `~/.cargo/share/man/` - Rust tools

## Why These Are Priority

1. **You actively use them** - Based on your installed packages
2. **Modern replacements** - These tools have different syntax than traditional Unix tools
3. **Not in Ubuntu archives** - ExplainShell's default dataset won't have these
4. **Complex options** - Tools like `rg`, `fd`, and `eza` have many flags that benefit from explanation
5. **Frequently updated** - These tools evolve rapidly, so having current man pages is valuable

## Next Steps

1. Run the collection script to gather all man pages
2. Process the priority tools first
3. Consider setting up a cron job to update man pages periodically
4. Optionally contribute back to explainshell's main repository
