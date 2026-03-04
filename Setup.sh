#!/bin/bash
set -euo pipefail

# ─── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
log()  { echo -e "${GREEN}[+]${NC} $*"; }
warn() { echo -e "${YELLOW}[!]${NC} $*"; }
die()  { echo -e "${RED}[-]${NC} $*" >&2; exit 1; }

# ─── Config ───────────────────────────────────────────────────────────────────
OPT=/opt
VENV="${OPT}/venv"
PIP="${VENV}/bin/pip"

# ─── Helpers ──────────────────────────────────────────────────────────────────
clone_or_update() {
    local repo="$1" dir="$2"
    if [[ -d "$dir/.git" ]]; then
        warn "$dir exists, pulling latest..."
        git -C "$dir" pull --ff-only
    else
        git clone "$repo" "$dir"
    fi
}

# ─── Preflight ────────────────────────────────────────────────────────────────
[[ $EUID -eq 0 ]] || die "Run as root."
mkdir -p "$OPT"

# ─── System deps ──────────────────────────────────────────────────────────────
log "Installing system packages..."
apt-get update -qq

# Install python3.9-dev only if available, otherwise skip gracefully
PY39_PKG=""
if apt-cache show python3.9-dev &>/dev/null 2>&1; then
    PY39_PKG="python3.9 python3.9-dev"
    log "python3.9-dev found, will install."
else
    warn "python3.9-dev not available in repos — skipping (python3-dev will be used instead)."
fi

apt-get install -y --no-install-recommends \
    python3 python3-dev python3-venv python3-pip \
    $PY39_PKG \
    golang neovim ruby-full \
    libpcap-dev libxml2-dev libxslt1-dev git wget curl \
    bettercap mitm6 pipx \
    certipy-ad

# ─── Shared venv ──────────────────────────────────────────────────────────────
log "Creating shared venv at ${VENV}..."
python3 -m venv "$VENV"
"$PIP" install --upgrade pip wheel Cython

# ─── Kerbrute ─────────────────────────────────────────────────────────────────
log "Installing kerbrute..."
mkdir -p "${OPT}/kerbrute"
wget -qO "${OPT}/kerbrute/kerbrute_linux_amd64" \
    https://github.com/ropnop/kerbrute/releases/download/v1.0.3/kerbrute_linux_amd64
chmod +x "${OPT}/kerbrute/kerbrute_linux_amd64"
ln -sf "${OPT}/kerbrute/kerbrute_linux_amd64" /usr/local/bin/kerbrute

# ─── Clone all Python repos ───────────────────────────────────────────────────
log "Cloning repos..."
declare -A REPOS=(
    [impacket]=https://github.com/Fortra/impacket.git
    [PKINITtools]=https://github.com/dirkjanm/PKINITtools.git
    [ldapdomaindump]=https://github.com/dirkjanm/ldapdomaindump.git
    [PrivExchange]=https://github.com/dirkjanm/PrivExchange.git
    [NetNTLMtoSilverTicket]=https://github.com/NotMedic/NetNTLMtoSilverTicket.git
    [PetitPotam]=https://github.com/topotam/PetitPotam.git
    [lsassy]=https://github.com/Hackndo/lsassy.git
    [LdapRelayScan]=https://github.com/zyn3rgy/LdapRelayScan.git
    [BloodHound.py]=https://github.com/fox-it/BloodHound.py.git
    [Responder]=https://github.com/lgandx/Responder.git
    [Coercer]=https://github.com/p0dalirius/Coercer.git
    [PCredz]=https://github.com/lgandx/PCredz.git
    [python-libpcap]=https://github.com/caizhengxin/python-libpcap.git
    [SeeYouCM-Thief]=https://github.com/trustedsec/SeeYouCM-Thief.git
    [feroxbuster]=https://github.com/epi052/feroxbuster.git
)

for name in "${!REPOS[@]}"; do
    clone_or_update "${REPOS[$name]}" "${OPT}/${name}"
done

# ─── Install Python tools into shared venv ────────────────────────────────────
log "Installing Python packages into shared venv..."

# Installable packages (have setup.py / pyproject.toml)
for tool in impacket lsassy BloodHound.py ldapdomaindump Coercer; do
    log "  Installing ${tool}..."
    "$PIP" install "${OPT}/${tool}"
done

# python-libpcap needs Cython (already installed above) at build time
log "  Installing python-libpcap..."
"$PIP" install "${OPT}/python-libpcap"

# requirements.txt-only tools
for tool in PKINITtools SeeYouCM-Thief PCredz LdapRelayScan; do
    req="${OPT}/${tool}/requirements.txt"
    if [[ -f "$req" ]]; then
        log "  Installing ${tool} deps..."
        "$PIP" install -r "$req"
    fi
done

# Make ldapdomaindump scripts executable
chmod +x "${OPT}/ldapdomaindump/ldapdomaindump.py" 2>/dev/null || true

# Symlink venv binaries onto PATH
log "Symlinking venv binaries to /usr/local/bin..."
for bin in "${VENV}/bin/"*; do
    bname=$(basename "$bin")
    [[ "$bname" =~ ^(python|python3|pip|pip3|activate|easy_install|wheel|Activate) ]] && continue
    ln -sf "$bin" "/usr/local/bin/${bname}"
done

# ─── Ruby / Gem tools ─────────────────────────────────────────────────────────
log "Installing evil-winrm..."
gem install evil-winrm

# ─── pipx tools ───────────────────────────────────────────────────────────────
#log "Installing donpapi via pipx..."
#pipx install donpapi --preinstall "lxml>=5.0.0"
#pipx ensurepath

# ─── Valkyrie binary NANO>vImM──────────────────────────────────────────────────────────
log "Installing Valkyrie..."
mkdir -p "${OPT}/Valkyrie"
wget -qO "${OPT}/Valkyrie/valk2" \
    https://github.com/Dirkenhymer/Valkyrie-2/releases/download/v0.1.3-beta/valk2
chmod +x "${OPT}/Valkyrie/valk2"
ln -sf "${OPT}/Valkyrie/valk2" /usr/local/bin/valk2

# ─── gowitness ────────────────────────────────────────────────────────────────
log "Installing gowitness..."
GOWITNESS_VER="2.5.0"
cd "$OPT"
wget -q "https://github.com/sensepost/gowitness/archive/refs/tags/${GOWITNESS_VER}.tar.gz"
tar -xf "${GOWITNESS_VER}.tar.gz"
rm "${GOWITNESS_VER}.tar.gz"
cd "gowitness-${GOWITNESS_VER}"
go build -o /usr/local/bin/gowitness
cd "$OPT"

# Google Chrome (required by gowitness)
log "Installing Google Chrome..."
wget -q https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
apt-get install -y ./google-chrome-stable_current_amd64.deb
rm google-chrome-stable_current_amd64.deb

# ─── Done ─────────────────────────────────────────────────────────────────────
log "All done!"
log "Activate the venv with: source ${VENV}/bin/activate"
