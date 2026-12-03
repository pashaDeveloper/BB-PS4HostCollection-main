#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
  echo 'Run this script with sudo bash.' >&2
  exit 1
fi

read -r -p 'Domain (e.g. site.example.com): ' domain
domain=${domain,,}
label='[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?'
if [[ ! $domain =~ ^($label\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || (( ${#domain} > 253 )); then
  echo 'Enter a public DNS hostname.' >&2
  exit 1
fi

if ! command -v systemctl >/dev/null || [[ ! -d /run/systemd/system ]]; then
  echo 'This installer requires a Linux server running systemd.' >&2
  exit 1
fi

if ! command -v git >/dev/null; then
  if ! command -v apt-get >/dev/null; then
    echo 'Install Git before running this script.' >&2
    exit 1
  fi
  apt-get update
  apt-get install -y git
fi

workspace=$(mktemp -d)
trap 'rm -rf -- "$workspace"' EXIT
project=$workspace/source
GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --single-branch --branch main \
  https://github.com/pashaDeveloper/BB-PS4HostCollection-main.git "$project"

assets=(index.html 505n672 900f g2all 13xxgr)
for asset in "${assets[@]}"; do
  if [[ ! -e $project/$asset || -n $(find "$project/$asset" -type l -print -quit) ]]; then
    echo "Missing asset or symbolic link: $asset" >&2
    exit 1
  fi
done

if ! systemctl is-active --quiet caddy; then
  if ! command -v ss >/dev/null; then
    echo 'Install iproute2 to check ports 80 and 443.' >&2
    exit 1
  fi
  if [[ -n $(ss -H -ltn '( sport = :80 or sport = :443 )') ]]; then
    echo 'Ports 80 or 443 are already in use. Use the existing reverse proxy for HTTPS.' >&2
    exit 1
  fi
fi

if ! command -v caddy >/dev/null; then
  if ! command -v apt-get >/dev/null; then
    echo 'Install Caddy as a systemd service before running this script.' >&2
    exit 1
  fi
  apt-get update
  apt-get install -y caddy
fi

config=/etc/caddy/Caddyfile
if [[ ! -f $config ]] || [[ $(systemctl show -p LoadState --value caddy.service) != loaded ]]; then
  echo 'A Caddy systemd service using /etc/caddy/Caddyfile is required.' >&2
  exit 1
fi

webroot=/var/www/bb-ps4host/$domain
snippet=/etc/caddy/bb-ps4host-$domain.caddy
install -d -m 0755 "$webroot"
for asset in "${assets[@]}"; do
  cp -R -- "$project/$asset" "$webroot/"
  chmod -R a+rX -- "$webroot/$asset"
done

backup=$workspace/backup
mkdir -- "$backup"
cp -p -- "$config" "$backup/Caddyfile"
if [[ -f $snippet ]]; then
  cp -p -- "$snippet" "$backup/site"
fi
applied=false
cleanup() {
  if [[ $applied == false ]]; then
    cp -p -- "$backup/Caddyfile" "$config"
    if [[ -f $backup/site ]]; then
      cp -p -- "$backup/site" "$snippet"
    else
      rm -f -- "$snippet"
    fi
  fi
  rm -rf -- "$workspace"
}
trap cleanup EXIT

cat > "$snippet" <<EOF
$domain {
    root * $webroot
    file_server {
        hide .git .env
    }
}
EOF

if ! grep -Fxq "import $snippet" "$config"; then
  printf '\nimport %s\n' "$snippet" >> "$config"
fi
caddy validate --config "$config" --adapter caddyfile
systemctl enable --now caddy
systemctl reload caddy
applied=true

printf '\nCaddy configured for https://%s\n' "$domain"
echo 'Certificate issuance requires the domain to point to this server and public access to ports 80/443.'
echo 'Check issuance with: sudo journalctl -u caddy -n 50 --no-pager'
