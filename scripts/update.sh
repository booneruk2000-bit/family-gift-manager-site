#!/usr/bin/env bash
# ==============================================================================
# Family Gift Manager Website — Pre-Update Snapshot, Pull `main` & Reload Caddy
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_INSTALL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
if [[ ! -d "${DEFAULT_INSTALL_DIR}/.git" ]]; then
  DEFAULT_INSTALL_DIR="/opt/fgm-website"
fi

INSTALL_DIR="${INSTALL_DIR:-${DEFAULT_INSTALL_DIR}}"
BRANCH="${BRANCH:-main}"
SERVICE_NAME="family-gift-manager"
SERVICE_GROUP="fgm-web"
BACKUP_ROOT="${INSTALL_DIR}/.backups"
KEEP_BACKUPS="${KEEP_BACKUPS:-10}"
BACKUP_ONLY=false
SKIP_BACKUP=false

for arg in "$@"; do
  case "$arg" in
    --backup-only)
      BACKUP_ONLY=true
      ;;
    --skip-backup)
      SKIP_BACKUP=true
      ;;
    -h|--help)
      echo "Usage: sudo $0 [--backup-only] [--skip-backup]"
      echo ""
      echo "  BRANCH=main (default)   Branch to pull from GitHub (override with BRANCH=dev)"
      echo "  --backup-only           Save a pre-update snapshot of site/ and exit without pulling"
      echo "  --skip-backup           Skip creating a pre-update snapshot"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg (use --help for usage)" >&2
      exit 1
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo $0)" >&2
  exit 1
fi

if [[ ! -d "${INSTALL_DIR}/.git" ]]; then
  echo "Installation not found at ${INSTALL_DIR}. Run install.sh first." >&2
  exit 1
fi

SNAPSHOT_NAME=""

# 1. Pre-Update Snapshot (runs BEFORE git fetch/reset so rollback is always 1 command)
if [[ "${SKIP_BACKUP}" = false ]] || [[ "${BACKUP_ONLY}" = true ]]; then
  PRE_COMMIT="$(git -C "${INSTALL_DIR}" rev-parse HEAD 2>/dev/null || echo 'unknown')"
  PRE_SHORT="$(git -C "${INSTALL_DIR}" rev-parse --short HEAD 2>/dev/null || echo 'local')"
  PRE_BRANCH="$(git -C "${INSTALL_DIR}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "${BRANCH}")"
  STAMP="$(date -u +%Y%m%d-%H%M%S)"
  SNAPSHOT_NAME="release-${STAMP}-${PRE_SHORT}"
  SNAPSHOT_DIR="${BACKUP_ROOT}/${SNAPSHOT_NAME}"

  mkdir -p "${SNAPSHOT_DIR}"
  chmod 700 "${BACKUP_ROOT}" "${SNAPSHOT_DIR}"

  echo "[fgm-update] Saving pre-update snapshot '${SNAPSHOT_NAME}'..."
  tar -czf "${SNAPSHOT_DIR}/site.tar.gz" -C "${INSTALL_DIR}" site
  if [[ -d "${INSTALL_DIR}/config" ]]; then
    tar -czf "${SNAPSHOT_DIR}/config.tar.gz" -C "${INSTALL_DIR}" config
  fi
  cat > "${SNAPSHOT_DIR}/meta.env" <<EOF
PRE_COMMIT=${PRE_COMMIT}
PRE_SHORT=${PRE_SHORT}
PRE_BRANCH=${PRE_BRANCH}
CREATED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF
  chmod 600 "${SNAPSHOT_DIR}/meta.env" "${SNAPSHOT_DIR}/site.tar.gz"
  ln -sfn "${SNAPSHOT_NAME}" "${BACKUP_ROOT}/latest"

  # Prune old snapshots beyond KEEP_BACKUPS
  if [[ "${KEEP_BACKUPS}" =~ ^[0-9]+$ ]] && [[ "${KEEP_BACKUPS}" -gt 0 ]]; then
    OLD_DIRS="$(ls -1dt "${BACKUP_ROOT}"/release-* 2>/dev/null | tail -n +$((KEEP_BACKUPS + 1)) || true)"
    if [[ -n "${OLD_DIRS}" ]]; then
      echo "${OLD_DIRS}" | while IFS= read -r d; do
        [[ -n "$d" ]] && rm -rf "$d"
      done
    fi
  fi

  SNAP_SIZE="$(du -sh "${SNAPSHOT_DIR}" | cut -f1)"
  echo "[fgm-update] Snapshot verified: .backups/${SNAPSHOT_NAME} (${SNAP_SIZE}, commit ${PRE_SHORT})"

  if [[ "${BACKUP_ONLY}" = true ]]; then
    echo "[fgm-update] Backup-only complete. Rollback with: sudo ./scripts/rollback.sh ${SNAPSHOT_NAME}"
    exit 0
  fi
fi

# 2. Pull latest branch from GitHub
echo "[fgm-update] Fetching latest '${BRANCH}' branch in ${INSTALL_DIR}..."
git -C "${INSTALL_DIR}" fetch origin "${BRANCH}"
git -C "${INSTALL_DIR}" checkout -B "${BRANCH}" "origin/${BRANCH}"
git -C "${INSTALL_DIR}" reset --hard "origin/${BRANCH}"

chown -R root:"${SERVICE_GROUP}" "${INSTALL_DIR}/site" "${INSTALL_DIR}/config" "${INSTALL_DIR}/scripts"
chmod -R g+rX "${INSTALL_DIR}/site" "${INSTALL_DIR}/config" "${INSTALL_DIR}/scripts"

# 3. Sync Caddyfile template upgrades (e.g. /blog* loopback reverse proxy) safely if different
CADDYFILE_PATH="/etc/family-gift-manager/Caddyfile"
if [[ -f "${CADDYFILE_PATH}" ]] && [[ -f "${INSTALL_DIR}/config/Caddyfile.template" ]]; then
  EXISTING_ADDR="$(awk '/^[^[:space:]#{]/ && /\{/ && $1 != "{" { print $1; exit }' "${CADDYFILE_PATH}")"
  if [[ -n "${EXISTING_ADDR}" ]]; then
    TMP_CADDY="$(mktemp)"
    sed \
      -e "s|__SITE_ADDRESS__|${EXISTING_ADDR}|g" \
      -e "s|__SITE_ROOT__|${INSTALL_DIR}/site|g" \
      "${INSTALL_DIR}/config/Caddyfile.template" > "${TMP_CADDY}"
    if ! cmp -s "${TMP_CADDY}" "${CADDYFILE_PATH}"; then
      echo "[fgm-update] Updating ${CADDYFILE_PATH} from Caddyfile.template (${EXISTING_ADDR})..."
      if caddy validate --config "${TMP_CADDY}" --adapter caddyfile >/dev/null 2>&1; then
        cp -a "${CADDYFILE_PATH}" "${CADDYFILE_PATH}.bak.$(date -u +%Y%m%d-%H%M%S)"
        mv "${TMP_CADDY}" "${CADDYFILE_PATH}"
        chown root:"${SERVICE_GROUP}" "${CADDYFILE_PATH}"
        chmod 640 "${CADDYFILE_PATH}"
      else
        rm -f "${TMP_CADDY}"
        echo "[fgm-update] Warning: skipped Caddyfile auto-update (validation failed); keeping existing Caddyfile." >&2
      fi
    else
      rm -f "${TMP_CADDY}"
    fi
  fi
fi

echo "[fgm-update] Restarting ${SERVICE_NAME}.service..."
systemctl restart "${SERVICE_NAME}.service"
systemctl is-active --quiet "${SERVICE_NAME}.service"
echo "[fgm-update] Updated successfully."
if [[ -n "${SNAPSHOT_NAME}" ]]; then
  echo "[fgm-update] To roll back to pre-update state (${PRE_SHORT}):"
  echo "             sudo ${INSTALL_DIR}/scripts/rollback.sh ${SNAPSHOT_NAME}"
fi
