#!/bin/bash
set -e

# Voice Agent — Idempotent Installer
# Safe to re-run on an already-configured machine.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODELS_DIR="$SCRIPT_DIR/models"
VENV_DIR="$SCRIPT_DIR/venv"

echo "=== Voice Agent Installer ==="
echo "Directory: $SCRIPT_DIR"
echo ""

# --- Homebrew packages ---
install_brew_pkg() {
    local pkg="$1"
    if brew list "$pkg" &>/dev/null; then
        echo "✓ $pkg already installed"
    else
        echo "→ Installing $pkg..."
        brew install "$pkg"
    fi
}

install_brew_cask() {
    local cask="$1"
    if brew list --cask "$cask" &>/dev/null; then
        echo "✓ $cask already installed"
    else
        echo "→ Installing $cask..."
        # Try /Applications first, fall back to ~/Applications if no admin rights
        brew install --cask "$cask" 2>/dev/null || {
            echo "  ⚠ No admin rights for /Applications — installing to ~/Applications"
            mkdir -p "$HOME/Applications"
            brew install --cask "$cask" --appdir="$HOME/Applications"
        }
    fi
}

echo "--- Homebrew packages ---"
install_brew_pkg sox
install_brew_pkg whisper-cpp
install_brew_pkg ffmpeg
echo ""

echo "--- Hammerspoon ---"
install_brew_cask hammerspoon
echo ""

# --- Python venv + Anthropic SDK ---
echo "--- Python environment ---"
if [ -d "$VENV_DIR" ]; then
    echo "✓ venv already exists"
else
    echo "→ Creating Python venv..."
    /usr/bin/python3 -m venv "$VENV_DIR"
fi

source "$VENV_DIR/bin/activate"

if python3 -c "import anthropic" &>/dev/null; then
    echo "✓ anthropic SDK already installed"
else
    echo "→ Installing anthropic SDK..."
    pip install --upgrade pip --quiet
    pip install anthropic --quiet
fi
echo ""

# --- Whisper model ---
echo "--- Whisper models ---"
WHISPER_MODELS_DIR="$MODELS_DIR"
mkdir -p "$WHISPER_MODELS_DIR"

download_model() {
    local name="$1"
    local file="$WHISPER_MODELS_DIR/ggml-${name}.bin"
    local url="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-${name}.bin"

    if [ -f "$file" ]; then
        echo "✓ ggml-${name}.bin already downloaded ($(du -h "$file" | cut -f1))"
    else
        echo "→ Downloading whisper model: ${name}..."
        curl -L --progress-bar -o "$file" "$url"
        if [ -f "$file" ]; then
            echo "✓ Downloaded: $(du -h "$file" | cut -f1)"
        else
            echo "✗ Download failed: $url"
            return 1
        fi
    fi
}

# large-v3-turbo is the default (1.5GB, 2-3x faster, same accuracy for short clips)
# large-v3 is the fallback (2.9GB, full accuracy)
download_model "large-v3-turbo"
download_model "large-v3"
echo ""

# --- Hammerspoon config ---
echo "--- Hammerspoon config ---"
HAMMERSPOON_DIR="$HOME/.hammerspoon"
HAMMERSPOON_LUA="$SCRIPT_DIR/hammerspoon/voice_agent.lua"

if [ -f "$HAMMERSPOON_LUA" ]; then
    mkdir -p "$HAMMERSPOON_DIR"

    # If init.lua exists and isn't our symlink, back it up
    if [ -f "$HAMMERSPOON_DIR/init.lua" ] && [ ! -L "$HAMMERSPOON_DIR/init.lua" ]; then
        echo "→ Backing up existing init.lua to init.lua.backup"
        cp "$HAMMERSPOON_DIR/init.lua" "$HAMMERSPOON_DIR/init.lua.backup"
    fi

    # Create symlink
    ln -sf "$HAMMERSPOON_LUA" "$HAMMERSPOON_DIR/init.lua"
    echo "✓ Hammerspoon init.lua symlinked to voice_agent.lua"
else
    echo "⚠ hammerspoon/voice_agent.lua not yet created — skipping symlink"
fi
echo ""

# --- .env file ---
echo "--- Environment config ---"
if [ -f "$SCRIPT_DIR/.env" ]; then
    echo "✓ .env file exists"
else
    echo "→ Creating .env from .env.example"
    cp "$SCRIPT_DIR/.env.example" "$SCRIPT_DIR/.env"
    echo "⚠ Edit .env to add your ANTHROPIC_API_KEY"
fi
echo ""

# --- Make scripts executable ---
echo "--- Permissions ---"
for script in record.sh transcribe.sh voice_agent.sh; do
    if [ -f "$SCRIPT_DIR/$script" ]; then
        chmod +x "$SCRIPT_DIR/$script"
        echo "✓ $script is executable"
    fi
done
echo ""

echo "=== Installation complete ==="
echo ""
echo "Next steps:"
echo "  1. Edit .env to set your ANTHROPIC_API_KEY"
echo "  2. Open Hammerspoon → grant Accessibility permission (System Settings → Privacy)"
echo "  3. In Hammerspoon menu bar → Install Command Line Tool (enables 'hs' CLI)"
echo "  4. Test recording:  ./record.sh"
echo "  5. Test transcription: ./transcribe.sh"
echo "  6. Test full pipeline: ./voice_agent.sh"
echo "  7. Add Hammerspoon to Login Items for auto-start on boot"
