#!/usr/bin/env bash
# Installs a pinned Terraform version into ~/.local/bin, after checking that the download is genuine:
#  1. the SHA256SUMS file is signed by HashiCorp's release key, and
#  2. the zip matches its checksum in that file.
# If either check fails, nothing is installed.
set -euo pipefail
trap 'echo "install-terraform.sh failed at line $LINENO. Nothing was installed." >&2' ERR

VERSION="${TERRAFORM_VERSION:-1.17.2}"
# HashiCorp's release signing key: https://www.hashicorp.com/trust/security
HASHICORP_KEY_FINGERPRINT="C874011F0AB405110D02105534365D9472D7468F"

case "$(uname -m)" in
  x86_64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) echo "Unsupported CPU: $(uname -m)" >&2; exit 1 ;;
esac
OS=$(uname -s | tr '[:upper:]' '[:lower:]')
ZIP="terraform_${VERSION}_${OS}_${ARCH}.zip"
BASE="https://releases.hashicorp.com/terraform/${VERSION}"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

echo "Downloading Terraform ${VERSION} (${OS}/${ARCH})..."
curl -fsSLO "${BASE}/${ZIP}"
curl -fsSLO "${BASE}/terraform_${VERSION}_SHA256SUMS"
curl -fsSLO "${BASE}/terraform_${VERSION}_SHA256SUMS.sig"
curl -fsSL https://www.hashicorp.com/.well-known/pgp-key.txt -o hashicorp.asc

# Check the signature against a keyring file that holds only HashiCorp's key. Nothing is imported,
# so this needs no gpg-agent and works with the minimal GnuPG on Amazon Linux 2023.
command -v gpg >/dev/null || { echo "GnuPG (gpg) is needed to check the download. Install gnupg2, then run this again." >&2; exit 1; }
export GNUPGHOME="$WORK/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --no-tty --dearmor < hashicorp.asc > hashicorp.gpg
# VALIDSIG ends with the fingerprint of the signer's primary key: it must be HashiCorp's release key.
if ! gpg --batch --no-tty --no-default-keyring --keyring "$WORK/hashicorp.gpg" --status-fd 1 \
    --verify "terraform_${VERSION}_SHA256SUMS.sig" "terraform_${VERSION}_SHA256SUMS" 2>gpg.log \
    | grep -q "^\[GNUPG:\] VALIDSIG .* ${HASHICORP_KEY_FINGERPRINT}\$"; then
  echo "The signature on the checksums isn't valid, or isn't from HashiCorp's release key. Not installing." >&2
  cat gpg.log >&2
  exit 1
fi
echo "Signature: OK (HashiCorp release key)"

# macOS has shasum instead of sha256sum.
if command -v sha256sum >/dev/null; then SHA256="sha256sum"; else SHA256="shasum -a 256"; fi
grep " ${ZIP}\$" "terraform_${VERSION}_SHA256SUMS" | $SHA256 -c -
unzip -q -o "$ZIP" terraform

mkdir -p "$HOME/.local/bin"
install -m 0755 terraform "$HOME/.local/bin/terraform"
echo "Installed $("$HOME/.local/bin/terraform" version | head -1) in ~/.local/bin"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "Add ~/.local/bin to your PATH: echo 'export PATH=\$HOME/.local/bin:\$PATH' >> ~/.bashrc && source ~/.bashrc" ;;
esac
