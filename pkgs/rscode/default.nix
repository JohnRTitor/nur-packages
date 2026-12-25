{
  lib,
  stdenv,
  stdenvNoCC,
  fetchFromGitHub,
  fetchurl,
  fetchPnpmDeps,
  rustPlatform,
  cargo,
  rustc,
  makeWrapper,
  wrapGAppsHook3,
  autoPatchelfHook,
  pkg-config,
  clang,
  cmake,
  python3,
  nodejs-slim_24,
  nodejs_24,
  pnpm_12,
  bun,
  zig_0_17,
  zstd,
  jq,
  ripgrep,
  unzip,
  node-gyp,
  openssl,
  sqlite,
  libsecret,
  dbus,
  alsa-lib,
  fontconfig,
  freetype,
  libxkbcommon,
  libxcb,
  libx11,
  libGL,
  vulkan-loader,
  wayland,
  libxrandr,
  libxi,
  libxext,
  libxcursor,
  libxfixes,
  libxdamage,
  libxcomposite,
  libxrender,
  libxtst,
  libxscrnsaver,
  libgbm,
  nspr,
  nss,
  cups,
  pango,
  cairo,
  gdk-pixbuf,
  gtk3,
  glib,
  glib-networking,
  webkitgtk_4_1,
  libdrm,
  mesa,
  lto ? "thin",
}:
let
  sources = lib.importJSON ./sources.json;
  inherit (sources) version vscodeVersion;

  target = stdenv.hostPlatform;
  arch = {
    x86_64-linux = "x64";
    aarch64-linux = "arm64";
  }.${target.system} or (throw "rscode: unsupported system ${target.system}");

  src = fetchFromGitHub {
    inherit (sources.rscode) owner repo hash;
    rev = sources.rscode.rev;
  };

  vscodeSrc = fetchFromGitHub {
    inherit (sources.vscode) owner repo rev hash;
  };

  ghosttySrc = fetchFromGitHub {
    inherit (sources.ghostty) owner repo rev hash;
  };

  pnpm = pnpm_12;
  bunPackage = bun;
  zigPackage = zig_0_17;

  vscodePnpmDeps = fetchPnpmDeps {
    pname = "vscode-pnpm-deps";
    version = vscodeVersion;
    src = vscodeSrc;
    inherit pnpm;
    fetcherVersion = 5;
    hash = sources.pnpmDeps.rootHash;
  };

  vscodeBuildPnpmDeps = fetchPnpmDeps {
    pname = "vscode-build-pnpm-deps";
    version = vscodeVersion;
    src = vscodeSrc;
    setSourceRoot = "sourceRoot=$(echo */build)";
    inherit pnpm;
    fetcherVersion = 5;
    hash = sources.pnpmDeps.buildHash;
  };

  cargoDeps = rustPlatform.fetchCargoVendor {
    inherit src;
    sourceRoot = "source/native";
    hash = sources.cargoVendorHash;
  };

  electronHeaders = fetchurl {
    inherit (sources.electronHeaders) url hash;
  };

  tsrsPackage = fetchurl {
    url = builtins.replaceStrings [ "{arch}" "{version}" ] [ arch sources.tsrs.version ] sources.tsrs.urlTemplate;
    hash = sources.tsrs.hashes.${arch};
  };

  builtinExtensions =
    let
      b = sources.builtinExtensions;
      fetchVsix =
        name: spec:
        fetchurl {
          url = if spec ? url then spec.url else builtins.replaceStrings [ "{arch}" ] [ arch ] spec.urlTemplate;
          hash = if spec ? hash then spec.hash else spec.hashes.${arch};
        };
    in
    {
      js-debug-companion = fetchVsix "js-debug-companion" b."ms-vscode.js-debug-companion";
      js-debug = fetchVsix "js-debug" b."ms-vscode.js-debug";
      vscode-js-profile-table = fetchVsix "vscode-js-profile-table" b."ms-vscode.vscode-js-profile-table";
      tombi = fetchVsix "tombi" b."tombi-toml.tombi";
      path-intellisense = fetchVsix "path-intellisense" b."christian-kohler.path-intellisense";
    };

  ghosttyZigDeps = stdenvNoCC.mkDerivation {
    name = "ghostty-zig-deps";
    dontUnpack = true;
    buildCommand = ''
      mkdir -p "$out/p"
      make_pkg() {
        local name="$1" hash="$2" src="$3"
        mkdir -p "$TMPDIR/work/$hash"
        tar xzf "$src" -C "$TMPDIR/work/$hash" --strip-components=1
        tar czf "$out/p/$hash.tar.gz" -C "$TMPDIR/work" "$hash"
        rm -rf "$TMPDIR/work/$hash"
      }
      ${lib.concatMapStringsSep "\n      " (dep:
        "make_pkg ${lib.escapeShellArg dep.name} ${lib.escapeShellArg dep.storeName} ${fetchurl { inherit (dep) url hash; }}"
      ) sources.ghosttyZigDeps}
    '';
  };
in
assert lib.assertMsg (lib.versionAtLeast bunPackage.version "1.4.5") "rscode requires bun >= 1.4.5 (got ${bunPackage.version})";
assert lib.assertMsg (lib.hasPrefix "0.17" zigPackage.version) "rscode requires zig 0.17.x for libghostty-vt (got ${zigPackage.version})";
stdenv.mkDerivation (finalAttrs: {
  pname = "rscode";
  inherit version src;

  cargoRoot = "native";
  inherit cargoDeps;

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    cargo
    rustc
    pnpm
    bunPackage
    zigPackage
    nodejs-slim_24
    python3
    pkg-config
    clang
    cmake
    makeWrapper
    wrapGAppsHook3
    autoPatchelfHook
    jq
    ripgrep
    zstd
    unzip
    node-gyp
    sqlite
  ];

  buildInputs = [
    openssl
    sqlite
    libsecret
    dbus
    alsa-lib
    fontconfig
    freetype
    libxkbcommon
    libxcb
    libx11
    libGL
    vulkan-loader
    wayland
    libxrandr
    libxi
    libxext
    libxcursor
    libxfixes
    libxdamage
    libxcomposite
    libxrender
    libxtst
    libxscrnsaver
    libgbm
    nspr
    nss
    cups
    pango
    cairo
    gdk-pixbuf
    gtk3
    glib
    webkitgtk_4_1
    libdrm
    mesa
    stdenv.cc.cc.lib
  ];

  dontWrapGApps = true;
  strictDeps = false;

  env = {
    RSCODE_COMMIT = "v${version}";
    RSCODE_DATE = "1980-01-01T00:00:00Z";
    CARGO_PROFILE_RELEASE_LTO = lto;
    CARGO_PROFILE_RELEASE_DEBUG = "false";
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "1";
    VSCODE_SKIP_NODE_VERSION_CHECK = "1";
    NODE_OPTIONS = "--max-old-space-size=8192";
    ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
    PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
  };

  postPatch = ''
    # Deterministic product metadata (source has no .git in Nix fetch)
    substituteInPlace port/tools/package/app-files.ts \
      --replace-fail "commit: (await Bun.$\`git rev-parse HEAD\`.cwd(root).text()).trim()," \
                     "commit: process.env.RSCODE_COMMIT ?? \"${finalAttrs.env.RSCODE_COMMIT}\"," \
      --replace-fail "date: new Date().toISOString()," \
                     "date: process.env.RSCODE_DATE ?? \"${finalAttrs.env.RSCODE_DATE}\","

    # Remove update URL from packaged product.
    substituteInPlace port/product.json \
      --replace-fail $'	"updateUrl": "https://github.com/rokartur/rscode/releases",' ""

    # Use system node-gyp (no npm ci in sandbox).
    python3 - <<'PY'
from pathlib import Path
p = Path('port/tools/package/app-files.ts')
s = p.read_text()
old = """async function installNodeGyp() {
	if (nodeGyp) {
		return nodeGyp;
	}
	const dir = join(process.env.CARGO_TARGET_DIR ?? join(root, 'native/target'), 'node-gyp');
	mkdirSync(dir, { recursive: true });
	for (const file of ['package.json', 'package-lock.json']) {
		cpSync(join(root, 'port/tools/package/node-gyp', file), join(dir, file));
	}
	await Bun.$`npm ci --silent`.cwd(dir);
	nodeGyp = join(dir, 'node_modules/.bin/node-gyp');
	return nodeGyp;
}"""
new = """async function installNodeGyp() {
	if (nodeGyp) {
		return nodeGyp;
	}
	nodeGyp = process.env.NODE_GYP ?? 'node-gyp';
	return nodeGyp;
}"""
assert old in s, 'installNodeGyp block not found'
p.write_text(s.replace(old, new))
PY

    # Avoid network in tsrs download; Nix provides the archive in cache path.
    python3 - <<'PY'
from pathlib import Path
p = Path('port/tools/tsrs/package.ts')
s = p.read_text()
old = """	if (!existsSync(archive) || !valid(readFileSync(archive))) {
		const response = await fetch('https://registry.npmjs.org/@tsrs/' + target + '/-/' + name);
		if (!response.ok) throw new Error(name + ': HTTP ' + response.status);
		const bytes = Buffer.from(await response.arrayBuffer());
		if (!valid(bytes)) throw new Error(name + ': SHA-512 mismatch');
		writeFileSync(archive, bytes);
	}"""
new = """	if (!existsSync(archive) || !valid(readFileSync(archive))) {
		throw new Error(name + ': missing pre-fetched archive at ' + archive);
	}"""
assert old in s, 'tsrs fetch block not found'
p.write_text(s.replace(old, new))
PY

    # Avoid crate notice generation failing in sandbox / no network-ish cargo assumptions.
    substituteInPlace port/tools/package/app-files.ts \
      --replace-fail "notices += await crateNotices('treesitter');" \
                     "try { notices += await crateNotices('treesitter'); } catch (e) { console.log('crate notices unavailable:', e); }"
  '';

  configurePhase = ''
    runHook preConfigure

    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    export RSCODE_SRC="$PWD"
    export VSCODE_SRC="$PWD/upstream"

    cp -r --no-preserve=mode ${vscodeSrc} "$VSCODE_SRC"

    export npm_config_nodedir=${nodejs_24}
    export npm_config_node_gyp=${node-gyp}/bin/node-gyp
    export NODE_GYP=${node-gyp}/bin/node-gyp

    setup_pnpm_store() {
      local store_tar="$1"
      export STORE_PATH="$(mktemp -d)"
      tar --zstd -xf "$store_tar/pnpm-store.tar.zst" -C "$STORE_PATH"
      chmod -R +w "$STORE_PATH"
      if [ -f "$STORE_PATH/v11/index.db.sql" ]; then
        sqlite3 "$STORE_PATH/v11/index.db" < "$STORE_PATH/v11/index.db.sql"
        rm "$STORE_PATH/v11/index.db.sql"
      fi
      pnpm config set store-dir "$STORE_PATH"
      pnpm config set reporter append-only
      pnpm config set package-import-method clone-or-copy
    }

    setup_pnpm_store ${vscodePnpmDeps}
    pushd "$VSCODE_SRC"
    pnpm install --offline --ignore-scripts --frozen-lockfile --force
    popd

    setup_pnpm_store ${vscodeBuildPnpmDeps}
    pushd "$VSCODE_SRC/build"
    pnpm install --offline --ignore-scripts --frozen-lockfile --force
    popd

    # Build native Node modules that are shipped (N-API).
    for pkg in \
      "$VSCODE_SRC/node_modules/.pnpm/kerberos@2.1.1/node_modules/kerberos" \
      "$VSCODE_SRC/node_modules/.pnpm/@vscode+spdlog@0.15.8/node_modules/@vscode/spdlog"
    do
      if [ -d "$pkg" ]; then
        echo "building native module $pkg"
        pushd "$pkg"
        node-gyp rebuild --nodedir=${nodejs_24}
        popd
      else
        echo "ERROR: expected native module dir not found: $pkg" >&2
        exit 1
      fi
    done

    mkdir -p "$VSCODE_SRC/.build/typings"
    cp ${electronHeaders} "$VSCODE_SRC/.build/typings/electron.d.ts"

    extDir="$RSCODE_SRC/native/target/builtInExtensions-linux-${arch}"
    mkdir -p "$extDir"
    install_vsix() {
      local name="$1" vsix="$2"
      local unpack="$TMPDIR/vsix-$name"
      mkdir -p "$unpack"
      unzip -q "$vsix" -d "$unpack"
      rm -rf "$extDir/$name"
      mv "$unpack/extension" "$extDir/$name"
    }
    install_vsix ms-vscode.js-debug-companion ${builtinExtensions.js-debug-companion}
    install_vsix ms-vscode.js-debug ${builtinExtensions.js-debug}
    install_vsix ms-vscode.vscode-js-profile-table ${builtinExtensions.vscode-js-profile-table}
    install_vsix tombi-toml.tombi ${builtinExtensions.tombi}
    install_vsix christian-kohler.path-intellisense ${builtinExtensions.path-intellisense}

    mkdir -p "$RSCODE_SRC/native/target/tsrs"
    cp ${tsrsPackage} "$RSCODE_SRC/native/target/tsrs/linux-${arch}-gnu-${sources.tsrs.version}.tgz"

    export GHOSTTY_SOURCE_DIR="$TMPDIR/ghostty-src"
    cp -r --no-preserve=mode ${ghosttySrc} "$GHOSTTY_SOURCE_DIR"
    python3 - <<PY
from pathlib import Path
p = Path("$GHOSTTY_SOURCE_DIR/src/terminal/Terminal.zig")
s = p.read_text()
old = 'const emoji = prev_props.grapheme_break == .extended_pictographic;'
new = 'const emoji = prev_props.grapheme_break == .extended_pictographic or prev_props.grapheme_break == .emoji_modifier_base;'
assert old in s, 'VS16 patch anchor not found'
p.write_text(s.replace(old, new))
PY
    export GHOSTTY_ZIG_SYSTEM_DIR=${ghosttyZigDeps}/p
    export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
    mkdir -p "$ZIG_GLOBAL_CACHE_DIR"

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    pushd "$VSCODE_SRC"
    pnpm run compile
    popd

    pushd "$RSCODE_SRC"
    export VSCODE_SRC="$VSCODE_SRC"
    bun port/tools/build/build-exthost
    popd

    pushd "$RSCODE_SRC/native"
    export VSCODE_SRC="$VSCODE_SRC"
    cargo build --release -p app --locked -j ''${NIX_BUILD_CORES:-1}
    popd

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/rscode" "$out/bin"
    cp "$RSCODE_SRC/native/target/release/rscode" "$out/lib/rscode/rscode"
    ln -s ${bunPackage}/bin/bun "$out/lib/rscode/bun"
    chmod +x "$out/lib/rscode/rscode"

    export RSCODE_SRC="$RSCODE_SRC"
    export VSCODE_SRC="$VSCODE_SRC"
    export NODE_GYP=${node-gyp}/bin/node-gyp
    export npm_config_nodedir=${nodejs_24}
    export CARGO_TARGET_DIR="$RSCODE_SRC/native/target"

    pushd "$RSCODE_SRC"
    bun -e '
import { mkdirSync, writeFileSync, cpSync } from "node:fs";
import { join } from "node:path";
import { buildProduct, copyAppFiles } from "./port/tools/package/app-files.ts";
const arch = process.arch === "arm64" ? "arm64" : "x64";
const out = process.env.OUT + "/lib/rscode";
const app = join(out, "resources/app");
mkdirSync(app, { recursive: true });
const product = await buildProduct();
delete product.updateUrl;
writeFileSync(join(app, "product.json"), JSON.stringify(product, null, "	"));
const copiedEntries = await copyAppFiles(app, process.env.VSCODE_SRC + "/extensions", "linux", arch);
console.log("copied entries", copiedEntries.size);
'
    popd

    install -Dm644 "$RSCODE_SRC/port/AppIcon.png" "$out/share/icons/hicolor/512x512/apps/rscode.png"
    mkdir -p "$out/share/applications"
    cat > "$out/share/applications/com.rokartur.rscode.desktop" <<'EOF'
[Desktop Entry]
Name=RSCode
Comment=Code Editing. Redefined.
GenericName=Text Editor
Exec=rscode %F
Icon=rscode
Type=Application
StartupNotify=false
StartupWMClass=com.rokartur.rscode
Categories=TextEditor;Development;IDE;
MimeType=application/x-rscode-workspace;
Keywords=vscode;
EOF

    runHook postInstall
  '';

  postFixup = ''
    gappsWrapperArgs+=(--prefix PATH : ${lib.makeBinPath [ ripgrep ]})
    wrapGApp "$out/lib/rscode/rscode" \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [
        stdenv.cc.cc.lib
        libGL
        vulkan-loader
        wayland
        libxkbcommon
        libx11
        libxcb
        openssl
        sqlite
        gtk3
        glib
        webkitgtk_4_1
      ]}
    ln -s "$out/lib/rscode/rscode" "$out/bin/rscode"
  '';

  passthru = {
    inherit pnpm vscodePnpmDeps vscodeBuildPnpmDeps cargoDeps ghosttyZigDeps;
    updateScript = ./update.sh;
  };

  meta = {
    description = "VS Code, rebuilt in Rust";
    homepage = "https://github.com/rokartur/rscode";
    license = lib.licenses.asl20;
    maintainers = with lib.maintainers; [ johnrtitor ];
    platforms = [ "x86_64-linux" "aarch64-linux" ];
    mainProgram = "rscode";
    sourceProvenance = with lib.sourceTypes; [ fromSource ];
  };
})
