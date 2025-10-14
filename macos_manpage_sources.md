# macOS Man Page Sources for ExplainShell

Based on your system, here are the main sources of man pages you should add to explainshell:

## Primary Man Page Locations on macOS

### 1. System Man Pages (Apple)
```bash
/usr/share/man/         # macOS system commands
/usr/local/share/man/   # User-installed software
/Applications/Xcode.app/Contents/Developer/usr/share/man/  # Xcode developer tools
```

### 2. Homebrew Man Pages
```bash
/opt/homebrew/share/man/  # ARM64 Homebrew (M1/M2 Macs)
/usr/local/share/man/     # Intel Homebrew
```

### 3. Programming Languages & Package Managers
```bash
# Python/Conda
/opt/miniconda3/share/man/
/opt/miniconda3/man/

# Ruby
/opt/homebrew/opt/ruby/share/man/

# Node.js
/opt/homebrew/opt/node@22/share/man/

# Rust
~/.cargo/share/man/
~/.rustup/toolchains/stable-aarch64-apple-darwin/share/man/

# PHP
/opt/homebrew/opt/php/share/man/
```

### 4. Database Tools
```bash
/opt/homebrew/opt/mysql-client/share/man/
/opt/homebrew/opt/postgresql@16/share/man/
/opt/homebrew/opt/neo4j/share/man/
```

### 5. Development Tools from Your System
Based on your installed packages, key man pages to index:

#### Version Control
- git
- gh (GitHub CLI)
- tig

#### Shell & Terminal Tools
- bash, zsh, fish
- tmux
- starship
- atuin
- thefuck
- eza (ls replacement)
- bat (cat replacement)
- fd (find replacement)
- ripgrep (grep replacement)
- fzf

#### Build Tools & Package Managers
- make, cmake
- brew
- composer
- cargo
- npm, yarn, bun
- wp-cli

#### System & Network Tools
- curl, wget
- rsync
- ssh, scp
- netcat
- cloudflared
- caddy

#### Text Processing
- jq, yq
- sed, awk
- pandoc
- ruff (Python formatter)

## Script to Collect All Man Pages

```bash
#!/bin/bash
# collect_macos_manpages.sh

OUTPUT_DIR="./manpages_collection"
mkdir -p "$OUTPUT_DIR"

# Function to safely copy man pages
copy_manpages() {
    local source="$1"
    local dest_prefix="$2"
    
    if [ -d "$source" ]; then
        echo "Processing: $source"
        find "$source" -type f \( -name "*.1" -o -name "*.1.gz" -o -name "*.2" \
            -o -name "*.3" -o -name "*.4" -o -name "*.5" -o -name "*.6" \
            -o -name "*.7" -o -name "*.8" -o -name "*.9" \) \
            -exec cp {} "$OUTPUT_DIR/${dest_prefix}_$(basename {})" \; 2>/dev/null
    fi
}

# System man pages
copy_manpages "/usr/share/man" "system"
copy_manpages "/usr/local/share/man" "local"

# Homebrew
copy_manpages "/opt/homebrew/share/man" "brew"

# Conda/Python
copy_manpages "/opt/miniconda3/share/man" "conda"

# Get man pages from specific tools
for tool in git gh tig tmux starship atuin eza bat fd rg fzf jq yq pandoc; do
    if command -v $tool &> /dev/null; then
        man_path=$(man -w $tool 2>/dev/null)
        if [ -n "$man_path" ]; then
            cp "$man_path" "$OUTPUT_DIR/tool_${tool}.gz" 2>/dev/null
        fi
    fi
done

echo "Man pages collected in $OUTPUT_DIR"
ls -la "$OUTPUT_DIR" | wc -l
```

## Processing for ExplainShell

To add these to explainshell:

1. **Collect the man pages** using the script above
2. **Process each man page** using the explainshell manager:
```bash
docker-compose exec -T web bash -c "PYTHONPATH=. python explainshell/manager.py --log info /path/to/manpage.gz"
```

3. **Batch processing script**:
```bash
#!/bin/bash
for manpage in ./manpages_collection/*.gz; do
    echo "Processing: $manpage"
    docker cp "$manpage" explainshell_web_1:/tmp/
    docker-compose exec -T web bash -c "PYTHONPATH=. python explainshell/manager.py --log info /tmp/$(basename $manpage)"
done
```

## Priority Tools to Add

Based on your development workflow, prioritize adding man pages for:

1. **Modern CLI replacements**: eza, bat, fd, ripgrep, delta
2. **Development tools**: gh, cargo, bun, composer, wp-cli
3. **Shell enhancements**: starship, atuin, thefuck, fzf
4. **Container/Cloud**: docker, cloudflared, caddy
5. **Database CLIs**: mysql, psql, cypher-shell
6. **macOS specific**: brew, defaults, launchctl, mdls, mdfind

## Additional Sources

Consider also indexing:
- AWS CLI documentation
- Kubernetes kubectl docs
- Docker compose documentation
- npm/yarn package scripts
- Custom scripts from your dotfiles
