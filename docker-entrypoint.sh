#!/bin/sh
set -e

echo "==================================="
echo "ephemera — book downloader"
echo "==================================="

if [ -z "$AA_BASE_URL" ]; then
  echo "ERROR: AA_BASE_URL is required but not set"
  exit 1
fi

# Set Docker-friendly defaults (can be overridden by user)
export PORT="${PORT:-8286}"
export HOST="${HOST:-0.0.0.0}"
export NODE_ENV="${NODE_ENV:-production}"
export DB_PATH="${DB_PATH:-/app/data/database.db}"
export CRAWLEE_STORAGE_DIR="${CRAWLEE_STORAGE_DIR:-/app/.crawlee}"
export DOWNLOAD_FOLDER="${DOWNLOAD_FOLDER:-/app/downloads}"
export INGEST_FOLDER="${INGEST_FOLDER:-/app/ingest}"

# Create mounted directories (will be owned by host via volumes)
echo "Setting up directories..."
mkdir -p /app/data /app/downloads /app/ingest /app/.crawlee

if [ "$(id -u)" = "0" ]; then
  # Started as root (plain docker): create the PUID/PGID user, fix
  # ownership, and drop privileges via gosu.

  # Handle PUID/PGID for permission management
  PUID="${PUID:-1000}"
  PGID="${PGID:-100}"

  echo "Setting up user with PUID=$PUID and PGID=$PGID"

  # Create group if it doesn't exist
  GROUP_NAME="appgroup"
  if ! getent group "$PGID" >/dev/null 2>&1; then
    echo "Creating group with GID=$PGID"
    groupadd -g "$PGID" "$GROUP_NAME"
  else
    # Get existing group name for this GID
    GROUP_NAME=$(getent group "$PGID" | cut -d: -f1)
    echo "Using existing group: $GROUP_NAME (GID=$PGID)"
  fi

  # Create user if it doesn't exist
  USER_NAME="appuser"
  if ! getent passwd "$PUID" >/dev/null 2>&1; then
    echo "Creating user with UID=$PUID"
    useradd -u "$PUID" -g "$GROUP_NAME" -d /app -s /sbin/nologin "$USER_NAME"
  else
    # Get existing username for this UID
    USER_NAME=$(getent passwd "$PUID" | cut -d: -f1)
    echo "Using existing user: $USER_NAME (UID=$PUID)"
  fi

  # Fix ownership of the internal crawlee directory
  chown -R "$PUID:$PGID" /app/.crawlee

  RUN_AS="gosu $USER_NAME"
else
  # Started as an unprivileged user (e.g. Kubernetes runAsNonRoot):
  # skip user management and privilege dropping entirely. Writable
  # paths must be provided as volumes owned by (or writable to) the
  # current uid.
  echo "Running as non-root uid $(id -u); skipping user setup"
  RUN_AS=""
fi

# Run database migrations as the application user
echo "Running database migrations..."
cd /app/packages/api
$RUN_AS node dist/db/migrate.js || echo "Warning: Migrations may have failed, continuing anyway..."

# Start the application
cd /app/packages/api
echo "Starting server on port $PORT..."
echo "Application will be available at http://localhost:$PORT"
echo "==================================="

# Run Node.js server as the application user
# The server handles graceful shutdown via SIGTERM/SIGINT handlers
exec $RUN_AS node dist/index.js
