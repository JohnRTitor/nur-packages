#!/usr/bin/env bash
# Helper for offline pnpm installs from fetchPnpmDeps outputs.
# Usage: pnpm_install_from_store <store-tar-dir> <project-dir>

pnpm_install_from_store() {
  local store_tar_dir="$1"
  local project_dir="$2"
  local store_path

  store_path="$(mktemp -d)"
  tar --zstd -xf "$store_tar_dir/pnpm-store.tar.zst" -C "$store_path"
  chmod -R +w "$store_path"

  if [ -f "$store_path/v11/index.db.sql" ]; then
    sqlite3 "$store_path/v11/index.db" < "$store_path/v11/index.db.sql"
    rm "$store_path/v11/index.db.sql"
  fi

  pnpm config set store-dir "$store_path"
  pnpm config set reporter append-only
  pnpm config set package-import-method clone-or-copy

  pushd "$project_dir"
  pnpm install --offline --ignore-scripts --frozen-lockfile --force
  popd
}
