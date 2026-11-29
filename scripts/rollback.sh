#!/usr/bin/env bash
# ==============================================================================
# Family Gift Manager Website — Rollback to a Pre-Update Snapshot & Reload Caddy
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_INSTALL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
if [[ ! -d "${DEFAULT_INSTALL_DIR}/.git" ]]; then
  DEFAULT_INSTALL_DIR="/opt/fgm-website"
fi

INSTALL_DIR="${INSTALL_DIR:-${DEFAULT_INSTALL_DIR}}"
BACKUP_ROOT="${INSTALL_DIR}/.backups"
SERVICE_NAME="family-gift-manager"
SERVICE_GROUP="fgm-web"

LIST_ONLY=false
AUTO_YES=false
TARGET_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list|-l)
      LIST_ONLY=true
      ;;
    --yes|-y)
      AUTO_YES=true
      ;;
    -h|--help)
      echo "Usage: sudo $0 [--list] [--yes] [snapshot-name|latest]"
      echo ""
      echo "  --list, -l   List available website rollback snapshots"
      echo "  --yes, -y    Skip confirmation prompt"
      exit 0
      ;;
    -*)
      echo "Unknown option: $1 (use --help for usage)" >&2
      exit 1
      ;;
    *)
      TARGET_ARG="$1"
      ;;
  esac
  shift
done

if [[ "${LIST_ONLY}" = true ]]; then
  echo "============================================================"
  echo " 📦 Available Website Rollback Snapshots (${BACKUP_ROOT})"
  echo "============================================================"
  if [[ ! -d "${BACKUP_ROOT}" ]] || ! ls -1d "${BACKUP_ROOT}"/release-* >/dev/null 2>&1; then
    echo " (none found yet — run sudo ./scripts/update.sh first)"
    exit 0
  fi
  LATEST_TARGET="$(readlink "${BACKUP_ROOT}/latest" 2>/dev/null || echo '')"
  for dir in $(ls -1dt "${BACKUP_ROOT}"/release-* 2>/dev/null); do
    name="$(basename "$dir")"
    tag=""
    [[ "$name" = "${LATEST_TARGET}" ]] && tag="  <-- latest"
    if [[ -f "$dir/meta.env" ]]; then
      # shellcheck disable=SC1090
      source "$dir/meta.env"
      size="$(du -sh "$dir" 2>/dev/null | cut -f1 || echo '?')"
      echo " • $name | commit ${PRE_SHORT:-?} (${PRE_BRANCH:-?}) | $size | ${CREATED_AT:-?}${tag}"
    else
      echo " • $name${tag}"
    fi
  done
  exit 0
fi

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo $0 $*)" >&2
  exit 1
fi

TARGET_ARG="${TARGET_ARG:-latest}"
if [[ -d "${TARGET_ARG}" ]]; then
  SNAPSHOT_DIR="$(cd "${TARGET_ARG}" && pwd)"
elif [[ -d "${BACKUP_ROOT}/${TARGET_ARG}" ]]; then
  SNAPSHOT_DIR="$(cd "${BACKUP_ROOT}/${TARGET_ARG}" && pwd)"
else
  echo "❌ Snapshot not found: ${TARGET_ARG}" >&2
  echo "   Run 'sudo $0 --list' to see available snapshots." >&2
  exit 1
fi

if [[ ! -f "${SNAPSHOT_DIR}/site.tar.gz" ]] || [[ ! -f "${SNAPSHOT_DIR}/meta.env" ]]; then
  echo "❌ Snapshot is incomplete: ${SNAPSHOT_DIR}" >&2
  exit 1
fi

# shellcheck disable=SC1090
source "${SNAPSHOT_DIR}/meta.env"

echo "============================================================"
echo " ⏪ Family Gift Manager Website — Rollback Restore"
echo "============================================================"
echo " Snapshot:   $(basename "${SNAPSHOT_DIR}")"
echo " Created:    ${CREATED_AT:-unknown}"
echo " Git Target: ${PRE_SHORT:-unknown} (${PRE_BRANCH:-main})"
echo "============================================================"

if [[ "${AUTO_YES}" = false ]]; then
  printf "Type RESTORE to roll back the live website: "
  read -r CONFIRM
  if [[ "${CONFIRM}" != "RESTORE" ]]; then
    echo "Cancelled — nothing was changed."
    exit 1
  fi
fi

# 1. Restore git commit if present locally (keeps git state aligned)
if [[ -n "${PRE_COMMIT:-}" ]] && git -C "${INSTALL_DIR}" cat-file -e "${PRE_COMMIT}^{commit}" 2>/dev/null; then
  echo "[fgm-rollback] Resetting Git working tree to ${PRE_SHORT} (${PRE_BRANCH:-main})..."
  git -C "${INSTALL_DIR}" checkout -B "${PRE_BRANCH:-main}" "${PRE_COMMIT}"
  git -C "${INSTALL_DIR}" reset --hard "${PRE_COMMIT}"
fi

# 2. Always restore site/ verbatim from snapshot tarball (works even on shallow clones)
echo "[fgm-rollback] Restoring site/ from $(basename "${SNAPSHOT_DIR}")/site.tar.gz..."
rm -rf "${INSTALL_DIR}/site"
tar -xzf "${SNAPSHOT_DIR}/site.tar.gz" -C "${INSTALL_DIR}"

chown -R root:"${SERVICE_GROUP}" "${INSTALL_DIR}/site"
chmod -R g+rX "${INSTALL_DIR}/site"

echo "[fgm-rollback] Restarting ${SERVICE_NAME}.service..."
systemctl restart "${SERVICE_NAME}.service"
systemctl is-active --quiet "${SERVICE_NAME}.service"
echo "[fgm-rollback] 🎉 Website restored to ${PRE_SHORT} ($(basename "${SNAPSHOT_DIR}"))."
