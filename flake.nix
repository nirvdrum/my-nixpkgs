{
  description = "Personal Nix packages";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs?ref=nixos-26.11";

    # The last 26.05 revision used here, kept only for orion-browser's libjxl.
    nixpkgs-libjxl-0_11.url = "github:nixos/nixpkgs?rev=b3fe9581c9061c749abef42b6d4ee7b7c05c33fa";
  };

  outputs = { self, nixpkgs, nixpkgs-stable, nixpkgs-libjxl-0_11 }:
  let
    supportedSystems = [ "x86_64-linux" "aarch64-darwin" ];
    forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
  in
  {
    packages = forAllSystems (system:
      let pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      in {
        actual-cli = pkgs.callPackage ./pkgs/actual-cli { };
        deadbranch = pkgs.callPackage ./pkgs/deadbranch { };
        ds4 = pkgs.callPackage ./pkgs/ds4 { };
        fastmail = pkgs.callPackage ./pkgs/fastmail { };
        fastmail-cli = pkgs.callPackage ./pkgs/fastmail-cli { };
        fastmail-rules-cli = pkgs.callPackage ./pkgs/fastmail-rules-cli { };
        freecad-mcp = pkgs.callPackage ./pkgs/freecad-mcp { };
        freecad-weekly = pkgs.callPackage ./pkgs/freecad-weekly { };
        godot-dev = pkgs.callPackage ./pkgs/godot-dev { };
        godot-dev-mono = pkgs.callPackage ./pkgs/godot-dev { withMono = true; };
        msty-studio = pkgs.callPackage ./pkgs/msty-studio { };
        orion-browser = pkgs.callPackage ./pkgs/orion-browser {
          # The bundled WebKitGTK was compiled against libjxl 0.11
          # (SONAME libjxl.so.0.11), but nixpkgs unstable and 26.11 ship
          # newer versions. Pull 0.11.x from a pinned 26.05 revision, which
          # is cached on Hydra and requires no source build. Drop the pin
          # once Orion's WebKitGTK is built against a version we have.
          libjxl = nixpkgs-libjxl-0_11.legacyPackages.${system}.libjxl;
        };
        osxphotos = pkgs.callPackage ./pkgs/osxphotos { };
        textgen = pkgs.callPackage ./pkgs/textgen { };
        truenas-mcp = pkgs.callPackage ./pkgs/truenas-mcp { };
        unsloth-desktop = pkgs.callPackage ./pkgs/unsloth-desktop { };
        whispering = pkgs.callPackage ./pkgs/whispering { };
        wyoming-openai = pkgs.callPackage ./pkgs/wyoming-openai { };
      }
      // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
        strix-llama-cpp-rocm = pkgs.callPackage ./pkgs/strix-llama-cpp { variant = "rocm"; };
        strix-llama-cpp-vulkan = pkgs.callPackage ./pkgs/strix-llama-cpp { variant = "vulkan"; };
        textgen-vulkan = pkgs.callPackage ./pkgs/textgen { variant = "vulkan"; };
        textgen-rocm = pkgs.callPackage ./pkgs/textgen { variant = "rocm"; };
      }
      // nixpkgs.lib.optionalAttrs (system == "aarch64-darwin") {
        h3c = pkgs.callPackage ./pkgs/h3c { };
        vibe = pkgs.callPackage ./pkgs/vibe { };
      }
      // {
        default = self.packages.${system}.freecad-weekly;
      });

    apps = forAllSystems (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        # Queries the npm registry for the latest stable @actual-app/cli
        # release, regenerates the vendored production package-lock.json (the
        # published tarball ships none), prefetches the source and npm-deps
        # hashes, and rewrites the derivation. Must be run from the root of
        # the flake checkout.
        updateActualCliScript = pkgs.writeText "update-actual-cli.py" ''
          import json
          import os
          import re
          import subprocess
          import sys
          import tarfile
          import tempfile
          import urllib.request

          if len(sys.argv) != 6:
              print("usage: update-actual-cli.py <derivation> <lockfile> <npm> <prefetch-npm-deps> <nix>", file=sys.stderr)
              sys.exit(1)

          derivation = sys.argv[1]
          lockfile = sys.argv[2]
          npm = sys.argv[3]
          prefetch_npm_deps = sys.argv[4]
          nix = sys.argv[5]

          registry = "https://registry.npmjs.org/@actual-app/cli"

          if not os.path.exists(derivation):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching @actual-app/cli dist-tags...")
          request = urllib.request.Request(
              registry,
              headers={"User-Agent": "nix-update-actual-cli/1.0"},
          )
          with urllib.request.urlopen(request) as response:
              meta = json.load(response)

          latest = meta["dist-tags"]["latest"]

          with open(derivation) as f:
              content = f.read()

          current = re.search(r'version = "([^"]+)"', content).group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          tarball_url = f"https://registry.npmjs.org/@actual-app/cli/-/cli-{latest}.tgz"

          def nix_prefetch_file(url):
              result = subprocess.run(
                  [nix, "store", "prefetch-file", "--json", url],
                  capture_output=True, text=True,
              )
              if result.returncode == 0:
                  data = json.loads(result.stdout)
                  h = data.get("hash")
                  if h:
                      return h
              # Fall back to the human-readable output of older Nix versions.
              result = subprocess.run(
                  [nix, "store", "prefetch-file", url],
                  capture_output=True, text=True,
              )
              m = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not m:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  print(result.stdout + result.stderr, file=sys.stderr)
                  sys.exit(1)
              return m.group(1)

          print("Prefetching source tarball hash...")
          src_hash = nix_prefetch_file(tarball_url)

          print("Regenerating production package-lock.json...")
          with tempfile.TemporaryDirectory() as tmp:
              tarball_path = os.path.join(tmp, "cli.tgz")
              with urllib.request.urlopen(tarball_url) as response, open(tarball_path, "wb") as out:
                  out.write(response.read())

              with tarfile.open(tarball_path, "r:gz") as tar:
                  tar.extractall(tmp)

              src_dir = os.path.join(tmp, "package")

              # npm's output is captured to keep a successful run quiet, so it
              # must be surfaced explicitly on failure. Otherwise, the only
              # thing reported is a bare CalledProcessError traceback.
              try:
                  subprocess.run(
                      [npm, "install", "--package-lock-only", "--omit=dev", "--no-audit", "--no-fund"],
                      cwd=src_dir, check=True,
                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                  )
              except subprocess.CalledProcessError as e:
                  print(e.output, file=sys.stderr)
                  print("error: npm failed to generate package-lock.json", file=sys.stderr)
                  sys.exit(1)

              with open(os.path.join(src_dir, "package-lock.json"), "rb") as src, open(lockfile, "wb") as dst:
                  dst.write(src.read())

          print("Prefetching npm deps hash...")
          result = subprocess.run(
              [prefetch_npm_deps, lockfile],
              capture_output=True, text=True,
          )
          npm_deps_hash = result.stdout.strip().splitlines()[-1].strip() if result.stdout.strip() else ""
          if not npm_deps_hash.startswith("sha256-"):
              print("error: could not determine npm deps hash", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(cli-\$\{version\}\.tgz";\n\s+hash = ")[^"]+(";)',
              lambda m: m.group(1) + src_hash + m.group(2),
              content,
          )
          content = re.sub(
              r'(npmDepsHash = ")[^"]+(";)',
              lambda m: m.group(1) + npm_deps_hash + m.group(2),
              content,
          )

          with open(derivation, "w") as f:
              f.write(content)

          subprocess.run(["git", "add", derivation, lockfile], check=True)

          print(f"Updated {derivation} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/actual-cli/default.nix pkgs/actual-cli/package-lock.json")
        '';

        # Queries the Msty changelog for the latest version, fetches fresh hashes
        # for both the Linux AppImage and macOS DMG, and rewrites the derivation.
        # Must be run from the root of the flake checkout.
        updateMstyStudioScript = pkgs.writeText "update-msty-studio.py" ''
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/msty-studio/default.nix"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching Msty changelog...")
          req = urllib.request.Request(
              "https://msty.ai/changelog",
              headers={"User-Agent": "nix-update-msty-studio/1.0"},
          )
          with urllib.request.urlopen(req) as response:
              html = response.read().decode()

          # The changelog uses anchor IDs of the form id="msty-X.Y.Z" on each
          # release heading; the first match is the most recent release.
          match = re.search(r'id="msty-(\d+\.\d+\.\d+)"', html)
          if not match:
              print("error: could not determine latest version from changelog", file=sys.stderr)
              sys.exit(1)

          latest = match.group(1)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              m = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not m:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return m.group(1)

          # Hash the same versioned URLs the derivation fetches from. The
          # /app/latest/ paths serve a separate, more frequently rebuilt object
          # than /app/releases/<version>/, so hashing them yields a value that
          # never matches what the derivation downloads. A "?ver=" query string
          # does not select the versioned object either; the path must be used.
          # Starting with 3.0.0, versioned assets live under a directory named
          # for the major version. The old unprefixed path returns a 404 for
          # these releases even though the changelog already lists them.
          release_base = f"https://next-assets.msty.studio/app/releases/v{latest.split('.')[0]}/{latest}"

          print("Fetching Linux AppImage hash...")
          linux_hash = prefetch_hash(f"{release_base}/linux/MstyStudio_x86_64.AppImage")

          print("Fetching macOS DMG hash...")
          macos_hash = prefetch_hash(f"{release_base}/mac/MstyStudio_arm64.dmg")

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(AppImage";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + linux_hash + m.group(2),
              content
          )
          content = re.sub(
              r'(arm64\.dmg[^"]*";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + macos_hash + m.group(2),
              content
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/msty-studio/default.nix")
        '';

        # Queries the godot-builds GitHub releases for the newest pre-release
        # snapshot (dev, beta, or rc tag) across all development cycles, so the
        # transitions from dev to beta to rc and from one cycle to the next
        # (e.g., 4.8-rc3 to 4.9-dev1) are followed without manual edits.
        # Fetches fresh hashes for the standard and mono archives on Linux
        # x86_64 and on macOS arm64 and x86_64, then rewrites the derivation.
        # Must be run from the root of the flake checkout.
        updateGodotDevScript = pkgs.writeText "update-godot-dev.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/godot-dev/default.nix"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          base_match = re.search(r'baseVersion = "([^"]+)"', content)
          pre_match = re.search(r'preLabel = "([^"]+)"', content)
          if not base_match or not pre_match:
              print("error: could not find baseVersion/preLabel in derivation", file=sys.stderr)
              sys.exit(1)

          current_base = base_match.group(1)
          current_pre = pre_match.group(1)
          current_tag = f"{current_base}-{current_pre}"
          print(f"Current: {current_tag}")

          # Fetch recent releases from the godot-builds repository.
          print("Fetching godot-builds release list...")
          tag_pattern = re.compile(r"^(\d+\.\d+)-(dev|beta|rc)(\d+)$")
          page = 1
          candidates = []

          while page <= 5:
              url = f"https://api.github.com/repos/godotengine/godot-builds/releases?per_page=50&page={page}"
              request = urllib.request.Request(
                  url,
                  headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-godot-dev"},
              )
              with urllib.request.urlopen(request) as response:
                  releases = json.load(response)

              if not releases:
                  break

              for release in releases:
                  tag = release.get("tag_name", "")
                  if tag_pattern.match(tag):
                      candidates.append(tag)

              page += 1

          if not candidates:
              print("error: no pre-release tags found", file=sys.stderr)
              sys.exit(1)

          # Sort candidates so that a newer base version wins, then rc > beta >
          # dev within a cycle, then higher snapshot numbers.
          phase_order = {"rc": 2, "beta": 1, "dev": 0}

          def sort_key(tag):
              m = tag_pattern.match(tag)
              base = tuple(int(part) for part in m.group(1).split("."))
              return (base, phase_order.get(m.group(2), -1), int(m.group(3)))

          if current_tag not in candidates:
              # The derivation may be pinned to a tag that has already fallen off
              # the pages we fetched; include it so the comparison below is sound.
              candidates.append(current_tag)

          candidates.sort(key=sort_key, reverse=True)
          latest_tag = candidates[0]
          print(f"Latest:  {latest_tag}")

          if current_tag == latest_tag:
              print("Already up to date.")
              sys.exit(0)

          if sort_key(latest_tag) < sort_key(current_tag):
              print(f"error: newest upstream tag {latest_tag} is older than current {current_tag}", file=sys.stderr)
              sys.exit(1)

          m = tag_pattern.match(latest_tag)
          new_base = m.group(1)
          new_pre = f"{m.group(2)}{m.group(3)}"

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              h = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not h:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return h.group(1)

          # Each entry maps an asset filename suffix (everything after the
          # "Godot_v<tag>_" prefix) to the regex that locates its hash in the
          # derivation.  The macOS hashes live in a per-architecture attribute
          # set, so they are matched by the attribute name within the block that
          # follows the corresponding URL.
          assets = [
              ("linux.x86_64.zip", r'(}_linux\.x86_64\.zip";\n\s+hash = ")[^"]*(")'),
              ("mono_linux_x86_64.zip", r'(_mono_linux_x86_64\.zip";\n\s+hash = ")[^"]*(")'),
              ("macos.arm64.zip", r'(}_macos\.\$\{macosArch}\.zip";\n\s+hash = \{\n\s+arm64 = ")[^"]*(")'),
              ("macos.x86_64.zip", r'(}_macos\.\$\{macosArch}\.zip";\n\s+hash = \{\n\s+arm64 = "[^"]*";\n\s+x86_64 = ")[^"]*(")'),
              ("mono_macos.arm64.zip", r'(_mono_macos\.\$\{macosArch}\.zip";\n\s+hash = \{\n\s+arm64 = ")[^"]*(")'),
              ("mono_macos.x86_64.zip", r'(_mono_macos\.\$\{macosArch}\.zip";\n\s+hash = \{\n\s+arm64 = "[^"]*";\n\s+x86_64 = ")[^"]*(")'),
          ]

          for suffix, pattern in assets:
              print(f"Fetching hash for {suffix}...")
              new_hash = prefetch_hash(
                  f"https://github.com/godotengine/godot-builds/releases/download/{latest_tag}/Godot_v{latest_tag}_{suffix}"
              )
              content, count = re.subn(pattern, lambda m: m.group(1) + new_hash + m.group(2), content)
              if count != 1:
                  print(f"error: expected exactly one hash slot for {suffix} in {DERIVATION}, found {count}", file=sys.stderr)
                  sys.exit(1)

          content = content.replace(
              f'baseVersion = "{current_base}"',
              f'baseVersion = "{new_base}"',
          )
          content = content.replace(
              f'preLabel = "{current_pre}"',
              f'preLabel = "{new_pre}"',
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current_tag} to {latest_tag}.")
          print("Stage the change with: git add pkgs/godot-dev/default.nix")
        '';

        # Queries the EpicenterHQ/epicenter GitHub releases for the newest
        # Whispering release tag (format: v<X.Y.Z>) and rewrites the
        # derivation with fresh hashes for the Linux x86_64 AppImage and the
        # macOS aarch64 .app tarball.  The monorepo also publishes non-
        # Whispering tags such as `_assets` and `models/<name>`; we filter
        # those out by both the tag regex and by verifying that the chosen
        # release ships a Whispering AppImage asset.  Must be run from the
        # root of the flake checkout.
        updateWhisperingScript = pkgs.writeText "update-whispering.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/whispering/default.nix"
          REPO_RELEASES_API = "https://api.github.com/repos/EpicenterHQ/epicenter/releases?per_page=30"
          TAG_PATTERN = re.compile(r"^v(\d+\.\d+\.\d+)$")

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching EpicenterHQ/epicenter release list...")
          request = urllib.request.Request(
              REPO_RELEASES_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-whispering"},
          )

          with urllib.request.urlopen(request) as response:
              releases = json.load(response)

          # Iterate in API order (newest first) until we find a tag that both
          # matches our version pattern and ships a Whispering asset.  This
          # protects against future tags in the monorepo that share the v*
          # prefix but are not Whispering releases.
          latest = None
          for release in releases:
              tag = release.get("tag_name", "")
              m = TAG_PATTERN.match(tag)
              if not m:
                  continue
              asset_names = [asset.get("name", "") for asset in release.get("assets", [])]
              if any(name.startswith("Whispering_") and name.endswith(".AppImage") for name in asset_names):
                  latest = m.group(1)
                  break

          if not latest:
              print("error: could not determine latest Whispering release tag", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              h = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not h:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return h.group(1)

          print("Fetching Linux x86_64 AppImage hash...")
          linux_hash = prefetch_hash(
              f"https://github.com/EpicenterHQ/epicenter/releases/download/v{latest}/Whispering_{latest}_amd64.AppImage"
          )

          print("Fetching macOS aarch64 .app tarball hash...")
          macos_hash = prefetch_hash(
              f"https://github.com/EpicenterHQ/epicenter/releases/download/v{latest}/Whispering_aarch64.app.tar.gz"
          )

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(amd64\.AppImage";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + linux_hash + m.group(2),
              content,
          )
          content = re.sub(
              r'(aarch64\.app\.tar\.gz";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + macos_hash + m.group(2),
              content,
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/whispering/default.nix")
        '';

        # Queries the FreeCAD/FreeCAD GitHub releases for the newest
        # weekly-YYYY.MM.DD pre-release and rewrites the derivation with fresh
        # hashes for both the Linux x86_64 AppImage and the macOS 15 aarch64
        # .dmg.  This replaces a plain nix-update invocation, which could only
        # ever see one of the two hashes: the derivation selects its source
        # inside an `if stdenvNoCC.hostPlatform.isLinux` conditional, so the
        # branch for the platform the updater is not running on is never
        # evaluated.  nix-update would bump the shared `version` along with the
        # hash it could see, silently repointing the other platform's URL at
        # the new tag while leaving its hash on the old build.  Must be run
        # from the root of the flake checkout.
        updateFreecadWeeklyScript = pkgs.writeText "update-freecad-weekly.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/freecad-weekly/default.nix"
          REPO_RELEASES_API = "https://api.github.com/repos/FreeCAD/FreeCAD/releases?per_page=30"
          TAG_PATTERN = re.compile(r"^weekly-(\d{4}\.\d{2}\.\d{2})$")

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching FreeCAD/FreeCAD release list...")
          request = urllib.request.Request(
              REPO_RELEASES_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-freecad-weekly"},
          )

          with urllib.request.urlopen(request) as response:
              releases = json.load(response)

          def assets_for(release, version):
              # A weekly is only a candidate if it ships both artifacts we
              # package.  Not every weekly builds every platform: the
              # 2026.08.05 release, for instance, omitted the macOS 10 x86_64
              # .dmg that its neighbours published.
              names = [asset.get("name", "") for asset in release.get("assets", [])]
              linux = f"FreeCAD_weekly-{version}-Linux-x86_64.AppImage"
              macos = f"FreeCAD_weekly-{version}-macOS15-arm64.dmg"
              return linux in names and macos in names

          # Stable releases are interleaved with the weeklies in the API's
          # ordering, which follows creation date, so the newest weekly is not
          # reliably the first entry.  Collect every complete candidate and
          # take the maximum date rather than trusting the ordering.
          candidates = []
          for release in releases:
              m = TAG_PATTERN.match(release.get("tag_name", ""))
              if m and assets_for(release, m.group(1)):
                  candidates.append(m.group(1))

          if not candidates:
              print("error: could not determine latest FreeCAD weekly release", file=sys.stderr)
              sys.exit(1)

          latest = max(candidates)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              h = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not h:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return h.group(1)

          print("Fetching Linux x86_64 AppImage hash...")
          linux_hash = prefetch_hash(
              f"https://github.com/FreeCAD/FreeCAD/releases/download/weekly-{latest}/FreeCAD_weekly-{latest}-Linux-x86_64.AppImage"
          )

          print("Fetching macOS aarch64 .dmg hash...")
          macos_hash = prefetch_hash(
              f"https://github.com/FreeCAD/FreeCAD/releases/download/weekly-{latest}/FreeCAD_weekly-{latest}-macOS15-arm64.dmg"
          )

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(Linux-x86_64\.AppImage";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + linux_hash + m.group(2),
              content,
          )
          content = re.sub(
              r'(macOS15-arm64\.dmg";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + macos_hash + m.group(2),
              content,
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/freecad-weekly/default.nix")
        '';

        # Queries the unslothai/unsloth GitHub releases for the newest release
        # tag that ships an Unsloth Desktop asset.  The repository's releases
        # are mostly model announcements (e.g. "Qwen3.8-27B") rather than app
        # versions, so every release is inspected for a "Desktop" asset
        # rather than trusting release ordering alone.  Tags follow
        # "v<X.Y.Z>-beta"; asset filenames carry no version at all, so the tag
        # is the only thing that distinguishes one release's download URL from
        # another's.  Must be run from the root of the flake checkout.
        updateUnslothDesktopScript = pkgs.writeText "update-unsloth-desktop.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/unsloth-desktop/default.nix"
          REPO_RELEASES_API = "https://api.github.com/repos/unslothai/unsloth/releases?per_page=30"
          TAG_PATTERN = re.compile(r"^v(\d+\.\d+\.\d+-beta)$")

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching unslothai/unsloth release list...")
          request = urllib.request.Request(
              REPO_RELEASES_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-unsloth-desktop"},
          )

          with urllib.request.urlopen(request) as response:
              releases = json.load(response)

          latest = None
          for release in releases:
              tag = release.get("tag_name", "")
              m = TAG_PATTERN.match(tag)
              if not m:
                  continue
              asset_names = [asset.get("name", "") for asset in release.get("assets", [])]
              if any(name.startswith("Unsloth-Desktop-") for name in asset_names):
                  latest = m.group(1)
                  break

          if not latest:
              print("error: could not determine latest Unsloth Desktop release tag", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              h = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not h:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return h.group(1)

          print("Fetching Linux AppImage hash...")
          linux_hash = prefetch_hash(
              f"https://github.com/unslothai/unsloth/releases/download/v{latest}/Unsloth-Desktop-Linux.AppImage"
          )

          print("Fetching macOS DMG hash...")
          macos_hash = prefetch_hash(
              f"https://github.com/unslothai/unsloth/releases/download/v{latest}/Unsloth-Desktop-MacOS.dmg"
          )

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(Linux\.AppImage";\n\s+hash = ")[^"]*(")',
              lambda m: m.group(1) + linux_hash + m.group(2),
              content,
          )
          content = re.sub(
              r'(MacOS\.dmg";\n\s+hash = ")[^"]*(")',
              lambda m: m.group(1) + macos_hash + m.group(2),
              content,
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/unsloth-desktop/default.nix")
        '';

        # Queries the oobabooga/textgen GitHub releases for the newest
        # release tag (format: v<X.Y.Z>), fetches fresh hashes for all
        # variant assets (cpu, vulkan, rocm on Linux; arm64 on macOS),
        # and rewrites the derivation.  Must be run from the root of
        # the flake checkout.
        updateTextgenScript = pkgs.writeText "update-textgen.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/textgen/default.nix"
          REPO_RELEASES_API = "https://api.github.com/repos/oobabooga/textgen/releases?per_page=10"
          TAG_PATTERN = re.compile(r"^v(\d+\.\d+)$")

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching textgen release list...")
          request = urllib.request.Request(
              REPO_RELEASES_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-textgen"},
          )

          with urllib.request.urlopen(request) as response:
              releases = json.load(response)

          latest = None
          for release in releases:
              tag = release.get("tag_name", "")
              m = TAG_PATTERN.match(tag)
              if m:
                  latest = m.group(1)
                  break

          if not latest:
              print("error: could not determine latest release tag", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          def prefetch_hash(url):
              result = subprocess.run(
                  ["nix", "store", "prefetch-file", url],
                  capture_output=True, text=True
              )
              h = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
              if not h:
                  print(f"error: could not fetch hash for {url}", file=sys.stderr)
                  sys.exit(1)
              return h.group(1)

          # Linux variants: cpu, vulkan, rocm; macOS: arm64
          variants = ["linux-cpu", "linux-vulkan", "linux-rocm", "macos-arm64"]
          hash_map = {}

          # The ROCm asset has ".2" appended to the variant name
          def asset_suffix(v):
              if v == "linux-rocm":
                  return "linux-rocm7.2"
              return v

          for v in variants:
              suffix = asset_suffix(v)
              url = f"https://github.com/oobabooga/textgen/releases/download/v{latest}/textgen-portable-{latest}-{suffix}.tar.gz"
              print(f"Fetching hash for {v}...")
              hash_map[v] = prefetch_hash(url)

          # Replace version
          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)

          # Replace hashes in the hash attribute set
          for v in variants:
              key = v  # the nix attr key, e.g. "linux-cpu", "macos-arm64"
              content = re.sub(
                  rf'("{key}" \= \")[^"]+(")',
                  lambda m: m.group(1) + hash_map[v] + m.group(2),
                  content
              )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/textgen/default.nix")
        '';

        # Queries the fastmail-rules-cli main branch for the latest commit,
        # prefetches the source and vendor hashes, and rewrites the derivation.
        # No releases exist yet, so we track HEAD of main. Must be run from
        # the root of the flake checkout.
        updateFastmailRulesCliScript = pkgs.writeText "update-fastmail-rules-cli.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/fastmail-rules-cli/default.nix"
          BRANCH_API = "https://api.github.com/repos/dvcrn/fastmail-rules-cli/branches/main"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching fastmail-rules-cli latest commit...")
          request = urllib.request.Request(
              BRANCH_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-fastmail-rules-cli"},
          )
          with urllib.request.urlopen(request) as response:
              branch = json.load(response)

          latest_sha = branch["commit"]["sha"]
          latest_date = branch["commit"]["commit"]["committer"]["date"][:10]
          latest_version = f"unstable-{latest_date}"

          with open(DERIVATION) as f:
              content = f.read()

          current_rev = re.search(r'rev = "([^"]+)"', content).group(1)
          current_version = re.search(r'version = "([^"]+)"', content).group(1)
          print(f"Current: {current_version} ({current_rev[:7]})")
          print(f"Latest:  {latest_version} ({latest_sha[:7]})")

          if current_rev == latest_sha:
              print("Already up to date.")
              sys.exit(0)

          print("Updating derivation...")
          content = content.replace(f'version = "{current_version}"', f'version = "{latest_version}"', 1)
          content = content.replace(f'rev = "{current_rev}"', f'rev = "{latest_sha}"', 1)

          # Clear both hashes so nix build will recompute them.
          # Source hash is inside the fetchFromGitHub block (4-space indent).
          content = re.sub(
              r'(\s{4}hash = ")[^"]+(";)',
              r'\1\2',
              content
          )
          # vendorHash is at the top level (2-space indent).
          content = re.sub(
              r'(  vendorHash = ")[^"]+(";)',
              r'\1\2',
              content
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          # Stage the change so Nix can see the updated file.
          subprocess.run(["git", "add", DERIVATION], check=True)

          print(f"Building to obtain new hashes...")
          result = subprocess.run(
              ["nix", "build", ".#fastmail-rules-cli"],
              capture_output=True, text=True
          )

          # nix build will fail with the correct hashes in stderr.
          combined = result.stdout + result.stderr

          src_hash_match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", combined)
          vendor_hash_match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", combined[combined.find("vendor"):] if "vendor" in combined else combined)

          if not src_hash_match:
              print("error: could not determine new source hash", file=sys.stderr)
              print(combined, file=sys.stderr)
              sys.exit(1)

          new_src_hash = src_hash_match.group(1)

          # Reread the derivation (it may have been rebuilt).
          with open(DERIVATION) as f:
              content = f.read()

          # Insert source hash into the first empty hash = ""
          content = content.replace('hash = ""', f'hash = "{new_src_hash}"', 1)

          # Rebuild to get vendorHash now that source hash is correct.
          with open(DERIVATION, "w") as f:
              f.write(content)
          subprocess.run(["git", "add", DERIVATION], check=True)

          print(f"Building to obtain vendor hash...")
          result = subprocess.run(
              ["nix", "build", ".#fastmail-rules-cli"],
              capture_output=True, text=True
          )
          combined = result.stdout + result.stderr

          if result.returncode == 0:
              print("Build succeeded — vendor hash already resolved.")
          else:
              vendor_match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", combined)
              if vendor_match:
                  new_vendor_hash = vendor_match.group(1)
                  with open(DERIVATION) as f:
                      content = f.read()
                  content = content.replace('vendorHash = ""', f'vendorHash = "{new_vendor_hash}"')
                  with open(DERIVATION, "w") as f:
                      f.write(content)
                  subprocess.run(["git", "add", DERIVATION], check=True)

                  # Final build to confirm.
                  print("Running final build to confirm...")
                  result = subprocess.run(
                      ["nix", "build", ".#fastmail-rules-cli"],
                      capture_output=True, text=True
                  )
                  if result.returncode != 0:
                      print("error: final build failed", file=sys.stderr)
                      print(result.stdout + result.stderr, file=sys.stderr)
                      sys.exit(1)
              else:
                  print("error: could not determine vendor hash", file=sys.stderr)
                  print(combined, file=sys.stderr)
                  sys.exit(1)

          print(f"Updated {DERIVATION} from {current_version} to {latest_version}.")
          print("Stage the change with: git add pkgs/fastmail-rules-cli/default.nix")
        '';

        # Finds the newest date+SHA release tag (excluding the rolling "latest"
        # tag), fetches a fresh hash for the macOS ARM64 zip, and rewrites the
        # derivation. Must be run from the root of the flake checkout.
        updateVibeScript = pkgs.writeText "update-vibe.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/vibe/default.nix"
          REPO_RELEASES_API = "https://api.github.com/repos/lynaghk/vibe/releases?per_page=20"
          TAG_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}-[0-9a-f]{7}$")

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching Vibe release list...")
          request = urllib.request.Request(
              REPO_RELEASES_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-vibe-script"},
          )

          with urllib.request.urlopen(request) as response:
              releases = json.load(response)

          latest = None
          for release in releases:
              tag = release.get("tag_name", "")
              if TAG_PATTERN.match(tag):
                  latest = tag
                  break

          if not latest:
              print("error: could not determine latest date+SHA release tag", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          current_match = re.search(r'version = "([^"]+)"', content)
          if not current_match:
              print("error: could not find current version in derivation", file=sys.stderr)
              sys.exit(1)

          current = current_match.group(1)
          print(f"Current: {current}  Latest: {latest}")

          if current == latest:
              print("Already up to date.")
              sys.exit(0)

          url = f"https://github.com/lynaghk/vibe/releases/download/{latest}/vibe-macos-arm64.zip"

          print("Fetching macOS ARM64 zip hash...")
          result = subprocess.run(
              ["nix", "store", "prefetch-file", url],
              capture_output=True,
              text=True,
          )
          hash_match = re.search(r"hash '([^']+)'", result.stdout + result.stderr)
          if not hash_match:
              print(f"error: could not fetch hash for {url}", file=sys.stderr)
              sys.exit(1)

          new_hash = hash_match.group(1)

          content = content.replace(f'version = "{current}"', f'version = "{latest}"', 1)
          content = re.sub(
              r'(vibe-macos-arm64\.zip";\n\s+hash = ")[^"]+(")',
              lambda m: m.group(1) + new_hash + m.group(2),
              content,
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current} to {latest}.")
          print("Stage the change with: git add pkgs/vibe/default.nix")
        '';

        # Queries the ds4 GitHub repository for the latest commit on main,
        # prefetches the source hash, and rewrites the derivation with the
        # new rev (full SHA) and version date. No releases exist yet, so we
        # track HEAD of main. Must be run from the root of the flake checkout.
        updateDs4Script = pkgs.writeText "update-ds4.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/ds4/default.nix"
          BRANCH_API = "https://api.github.com/repos/antirez/ds4/branches/main"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching ds4 latest commit...")
          request = urllib.request.Request(
              BRANCH_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-ds4"},
          )
          with urllib.request.urlopen(request) as response:
              branch = json.load(response)

          latest_sha = branch["commit"]["sha"]
          latest_date = branch["commit"]["commit"]["committer"]["date"][:10]
          latest_version = f"unstable-{latest_date}"

          with open(DERIVATION) as f:
              content = f.read()

          current_rev = re.search(r'rev = "([^"]+)"', content).group(1)
          current_version = re.search(r'version = "([^"]+)"', content).group(1)
          print(f"Current: {current_version} ({current_rev[:7]})")
          print(f"Latest:  {latest_version} ({latest_sha[:7]})")

          if current_rev == latest_sha:
              print("Already up to date.")
              sys.exit(0)

          # fetchFromGitHub is a fetchzip derivation: its hash covers the
          # unpacked source tree, not the raw tarball bytes. nix-prefetch-url
          # --unpack computes the former; nix store prefetch-file would
          # compute the latter, producing a hash that never matches the build.
          archive_url = f"https://github.com/antirez/ds4/archive/{latest_sha}.tar.gz"
          print("Prefetching source hash...")
          result = subprocess.run(
              ["nix-prefetch-url", "--unpack", archive_url],
              capture_output=True, text=True
          )
          base32_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not base32_hash or result.returncode != 0:
              print(f"error: could not fetch hash for {archive_url}", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          # nix-prefetch-url emits the legacy base32 encoding; convert it to
          # the SRI format used throughout this flake.
          result = subprocess.run(
              ["nix", "hash", "convert", "--hash-algo", "sha256", "--to", "sri", base32_hash],
              capture_output=True, text=True
          )
          new_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not new_hash.startswith("sha256-"):
              print("error: could not convert hash to SRI format", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          content = content.replace(f'version = "{current_version}"', f'version = "{latest_version}"', 1)
          content = content.replace(f'rev = "{current_rev}"', f'rev = "{latest_sha}"', 1)
          content = re.sub(
              r'(hash = ")[^"]+(")',
              lambda m: m.group(1) + new_hash + m.group(2),
              content
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current_version} to {latest_version}.")
          print("Stage the change with: git add pkgs/ds4/default.nix")
        '';

        # Queries the halo-box/strix-llama.cpp GitHub repository for the
        # latest commit on master and rewrites the derivation with the new
        # rev, version date, source hash, build number, and npm dependency
        # hash. The fork's tags lag its optimization work by weeks, so we
        # track the head of master. Must be run from the root of the flake
        # checkout.
        updateStrixLlamaCppScript = pkgs.writeText "update-strix-llama-cpp.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/strix-llama-cpp/default.nix"
          REPO_API = "https://api.github.com/repos/halo-box/strix-llama.cpp"
          HEADERS = {"Accept": "application/vnd.github+json", "User-Agent": "nix-update-strix-llama-cpp"}

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching strix-llama.cpp latest commit...")
          request = urllib.request.Request(f"{REPO_API}/branches/master", headers=HEADERS)
          with urllib.request.urlopen(request) as response:
              branch = json.load(response)

          latest_sha = branch["commit"]["sha"]
          latest_date = branch["commit"]["commit"]["committer"]["date"][:10]
          latest_version = f"unstable-{latest_date}"

          with open(DERIVATION) as f:
              content = f.read()

          current_rev = re.search(r'rev = "([^"]+)"', content).group(1)
          current_version = re.search(r'version = "([^"]+)"', content).group(1)
          print(f"Current: {current_version} ({current_rev[:7]})")
          print(f"Latest:  {latest_version} ({latest_sha[:7]})")

          if current_rev == latest_sha:
              print("Already up to date.")
              sys.exit(0)

          # llama.cpp's build number is the commit count, which upstream reads
          # from git history that a GitHub archive does not carry. Requesting
          # one commit per page makes the page number of the "last" link in
          # the pagination header equal to that count.
          print("Counting commits for the build number...")
          request = urllib.request.Request(
              f"{REPO_API}/commits?sha={latest_sha}&per_page=1", headers=HEADERS
          )
          with urllib.request.urlopen(request) as response:
              link = response.headers.get("Link") or ""
          last_page = re.search(r'[?&]page=(\d+)>; rel="last"', link)
          build_number = last_page.group(1) if last_page else "1"

          # fetchFromGitHub is a fetchzip derivation: its hash covers the
          # unpacked source tree, not the raw tarball bytes. nix-prefetch-url
          # --unpack computes the former; nix store prefetch-file would
          # compute the latter, producing a hash that never matches the build.
          archive_url = f"https://github.com/halo-box/strix-llama.cpp/archive/{latest_sha}.tar.gz"
          print("Prefetching source hash...")
          result = subprocess.run(
              ["nix-prefetch-url", "--unpack", archive_url],
              capture_output=True, text=True
          )
          base32_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not base32_hash or result.returncode != 0:
              print(f"error: could not fetch hash for {archive_url}", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          # nix-prefetch-url emits the legacy base32 encoding; convert it to
          # the SRI format used throughout this flake.
          result = subprocess.run(
              ["nix", "hash", "convert", "--hash-algo", "sha256", "--to", "sri", base32_hash],
              capture_output=True, text=True
          )
          new_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not new_hash.startswith("sha256-"):
              print("error: could not convert hash to SRI format", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          content = content.replace(f'version = "{current_version}"', f'version = "{latest_version}"', 1)
          content = content.replace(f'rev = "{current_rev}"', f'rev = "{latest_sha}"', 1)
          content = re.sub(r'(\n    hash = ")[^"]+(")', lambda m: m.group(1) + new_hash + m.group(2), content, count=1)
          content = re.sub(r'(buildNumber = ")[^"]+(")', lambda m: m.group(1) + build_number + m.group(2), content, count=1)

          # The web UI's npm dependencies change far less often than the
          # source, but there is no way to tell without fetching them. Clear
          # the hash and let the fixed-output derivation report the real one.
          # Only the dependency fetch is built, not llama.cpp itself.
          content = re.sub(r'(npmDepsHash = ")[^"]*(")', r"\1\2", content, count=1)
          with open(DERIVATION, "w") as f:
              f.write(content)

          print("Building the npm dependencies to obtain their hash...")
          result = subprocess.run(
              ["nix", "build", "--no-link", ".#strix-llama-cpp-vulkan.npmDeps"],
              capture_output=True, text=True
          )
          npm_hash_match = re.search(r"got:\s+(sha256-[A-Za-z0-9+/=]+)", result.stdout + result.stderr)
          if not npm_hash_match:
              print("error: could not determine the npm dependency hash", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          content = content.replace('npmDepsHash = ""', f'npmDepsHash = "{npm_hash_match.group(1)}"', 1)
          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current_version} to {latest_version} (build {build_number}).")
          print("Stage the change with: git add pkgs/strix-llama-cpp/default.nix")
        '';

        # Queries PyPI for the newest wyoming-openai release and rewrites the
        # version and wheel hash in its derivation, along with any pinned wheel
        # that no longer satisfies the requirements declared by that release or
        # by the other pins. Pins that are still satisfied are left alone, so
        # exact upstream pins move and loose ranges do not. Source-built
        # overrides cannot be updated this way because they also need a vendor
        # hash, so an unsatisfied one is reported and the script exits non-zero
        # after writing everything else. Dependencies provided by nixpkgs are
        # left to the build's runtime dependency check.
        # Must be run from the root of the flake checkout.
        updateWyomingOpenaiScript = pkgs.writeText "update-wyoming-openai.py" ''
          import base64
          import json
          import re
          import sys
          import os
          import urllib.request

          from packaging.requirements import Requirement
          from packaging.specifiers import SpecifierSet
          from packaging.utils import canonicalize_name
          from packaging.version import Version

          DERIVATION = "pkgs/wyoming-openai/default.nix"
          ROOT = "wyoming-openai"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          cache = {}

          def pypi(name, version=None):
              path = f"{name}/{version}" if version else name
              if path not in cache:
                  with urllib.request.urlopen(f"https://pypi.org/pypi/{path}/json") as response:
                      cache[path] = json.load(response)
              return cache[path]

          def pure_wheel(files):
              return next((f for f in files if f["filename"].endswith("-none-any.whl")), None)

          def sri(wheel):
              return "sha256-" + base64.b64encode(bytes.fromhex(wheel["digests"]["sha256"])).decode()

          def wheel_tag(wheel):
              return wheel["filename"].split("-")[-3]

          def newest_matching(name, specifier, tag):
              """Returns the newest stable release in range whose wheel fetchWheel can still fetch."""
              candidates = []
              for version, files in pypi(name)["releases"].items():
                  parsed = Version(version)
                  live = [f for f in files if not f["yanked"]]
                  wheel = pure_wheel(live)
                  if parsed.is_prerelease or not wheel or wheel_tag(wheel) != tag:
                      continue
                  if specifier.contains(parsed):
                      candidates.append((parsed, version))
              return max(candidates)[1] if candidates else None

          with open(DERIVATION) as f:
              content = f.read()

          # The pins are read from the derivation so that adding or removing a
          # dependency there needs no change here.
          pnames = {}
          wheel_pins = {}
          tags = {}
          for match in re.finditer(r'pname = "([^"]+)";\s+version = "([^"]+)";', content):
              name = canonicalize_name(match.group(1))
              pnames[name] = match.group(1)
              wheel_pins[name] = match.group(2)
              window = content[match.end():content.index("};", match.end())]
              override = re.search(r'python = "([^"]+)";', window)
              tags[name] = override.group(1) if override else "py3"
          source_pins = {
              canonicalize_name(m.group(1)): m.group(2)
              for m in re.finditer(r'py\.([\w-]+)\.overridePythonAttrs \(_: rec \{\s+version = "([^"]+)";', content)
          }

          current = wheel_pins[ROOT]
          latest = pypi(ROOT)["info"]["version"]
          print(f"Current: {current}")
          print(f"Latest:  {latest}")
          if not pure_wheel(pypi(ROOT)["urls"]):
              print(f"error: {ROOT} {latest} has no wheel on PyPI", file=sys.stderr)
              sys.exit(1)

          targets = dict(wheel_pins)
          targets[ROOT] = latest

          def collect_constraints():
              """Walks the requirements of every pin reachable from the root at its target version."""
              constraints = {}
              pending = [(ROOT, frozenset())]
              seen = set()
              while pending:
                  name, extras = pending.pop()
                  if (name, extras) in seen:
                      continue
                  seen.add((name, extras))
                  for line in pypi(name, targets[name])["info"]["requires_dist"] or []:
                      requirement = Requirement(line)
                      environments = [{"extra": e} for e in extras] or [{"extra": ""}]
                      if requirement.marker and not any(requirement.marker.evaluate(e) for e in environments):
                          continue
                      dependency = canonicalize_name(requirement.name)
                      if dependency in targets or dependency in source_pins:
                          constraints[dependency] = constraints.get(dependency, SpecifierSet()) & requirement.specifier
                      if dependency in targets:
                          pending.append((dependency, frozenset(requirement.extras)))
              return constraints

          # Moving one pin can change what another must satisfy, so this repeats
          # until nothing moves. The bound guards against requirements that
          # would otherwise chase each other forever.
          problems = []
          for _ in range(10):
              constraints = collect_constraints()
              moved = False
              for name, specifier in constraints.items():
                  if name not in targets or specifier.contains(Version(targets[name]), prereleases=True):
                      continue
                  chosen = newest_matching(name, specifier, tags[name])
                  if chosen is None:
                      problem = f"{name}: no {tags[name]} wheel satisfies {specifier}; pinned at {targets[name]}"
                      if problem not in problems:
                          problems.append(problem)
                      continue
                  targets[name] = chosen
                  moved = True
              if not moved:
                  break
          else:
              problems.append("the pinned wheels did not settle on a consistent set of versions")

          for name, specifier in constraints.items():
              if name in source_pins and not specifier.contains(Version(source_pins[name]), prereleases=True):
                  problems.append(f"{name}: source-built override at {source_pins[name]} does not satisfy {specifier}")

          changed = []
          for name, version in targets.items():
              if version == wheel_pins[name]:
                  continue
              wheel = pure_wheel(pypi(name, version)["urls"])
              # Only the first version and hash after the pname belong to this
              # block, since every block in the file has the same shape.
              start = content.index(f'pname = "{pnames[name]}";')
              head = re.sub(r'version = "[^"]+"', f'version = "{version}"', content[start:], count=1)
              head = re.sub(r'hash = "[^"]*"', f'hash = "{sri(wheel)}"', head, count=1)
              content = content[:start] + head
              changed.append(f"{name} {wheel_pins[name]} -> {version}")

          if changed:
              with open(DERIVATION, "w") as f:
                  f.write(content)
              for line in changed:
                  print(f"Updated {line}")
              print("Stage the change with: git add pkgs/wyoming-openai/default.nix")
          else:
              print("Already up to date.")

          if problems:
              print("error: these dependencies need updating by hand:", file=sys.stderr)
              for problem in problems:
                  print(f"  {problem}", file=sys.stderr)
              sys.exit(1)
        '';

        # Queries the h3.c GitHub repository for the latest commit on main,
        # prefetches the source hash, and rewrites the derivation with the
        # new rev (full SHA) and version date. No releases exist yet, so we
        # track HEAD of main. Must be run from the root of the flake checkout.
        updateH3cScript = pkgs.writeText "update-h3c.py" ''
          import json
          import re
          import subprocess
          import sys
          import os
          import urllib.request

          DERIVATION = "pkgs/h3c/default.nix"
          BRANCH_API = "https://api.github.com/repos/antirez/h3.c/branches/main"

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          print("Fetching h3.c latest commit...")
          request = urllib.request.Request(
              BRANCH_API,
              headers={"Accept": "application/vnd.github+json", "User-Agent": "nix-update-h3c"},
          )
          with urllib.request.urlopen(request) as response:
              branch = json.load(response)

          latest_sha = branch["commit"]["sha"]
          latest_date = branch["commit"]["commit"]["committer"]["date"][:10]
          latest_version = f"unstable-{latest_date}"

          with open(DERIVATION) as f:
              content = f.read()

          current_rev = re.search(r'rev = "([^"]+)"', content).group(1)
          current_version = re.search(r'version = "([^"]+)"', content).group(1)
          print(f"Current: {current_version} ({current_rev[:7]})")
          print(f"Latest:  {latest_version} ({latest_sha[:7]})")

          if current_rev == latest_sha:
              print("Already up to date.")
              sys.exit(0)

          # fetchFromGitHub is a fetchzip derivation: its hash covers the
          # unpacked source tree, not the raw tarball bytes. nix-prefetch-url
          # --unpack computes the former; nix store prefetch-file would
          # compute the latter, producing a hash that never matches the build.
          archive_url = f"https://github.com/antirez/h3.c/archive/{latest_sha}.tar.gz"
          print("Prefetching source hash...")
          result = subprocess.run(
              ["nix-prefetch-url", "--unpack", archive_url],
              capture_output=True, text=True
          )
          base32_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not base32_hash or result.returncode != 0:
              print(f"error: could not fetch hash for {archive_url}", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          # nix-prefetch-url emits the legacy base32 encoding; convert it to
          # the SRI format used throughout this flake.
          result = subprocess.run(
              ["nix", "hash", "convert", "--hash-algo", "sha256", "--to", "sri", base32_hash],
              capture_output=True, text=True
          )
          new_hash = result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
          if not new_hash.startswith("sha256-"):
              print("error: could not convert hash to SRI format", file=sys.stderr)
              print(result.stdout + result.stderr, file=sys.stderr)
              sys.exit(1)

          content = content.replace(f'version = "{current_version}"', f'version = "{latest_version}"', 1)
          content = content.replace(f'rev = "{current_rev}"', f'rev = "{latest_sha}"', 1)
          content = re.sub(
              r'(hash = ")[^"]+(")',
              lambda m: m.group(1) + new_hash + m.group(2),
              content
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current_version} to {latest_version}.")
          print("Stage the change with: git add pkgs/h3c/default.nix")
        '';

        # Resolves the commit that Kagi's Flatpak repository currently exposes
        # for the Orion beta ref, and rewrites the derivation with that commit,
        # its version, and its output hash.
        #
        # Orion has no release feed and no versioned download URL, so the
        # OSTree repository is the only update source.  Two properties of
        # OSTree make this cheap: commit metadata can be fetched without any
        # content, and a partial pull can retrieve just the AppStream metainfo
        # file that carries the version number.  Both cost a couple of
        # kilobytes, so the 75 MiB content pull only happens once the commit
        # has actually moved.
        #
        # Must be run from the root of the flake checkout.
        updateOrionBrowserScript = pkgs.writeText "update-orion-browser.py" ''
          import os
          import re
          import shutil
          import subprocess
          import sys
          import tempfile
          import xml.etree.ElementTree as ElementTree

          DERIVATION = "pkgs/orion-browser/default.nix"
          REMOTE_URL = "https://flatpak.orionbrowser.com/repo/beta/"
          REMOTE_REF = "app/com.kagi.Orion/x86_64/beta"
          METAINFO_SUBPATH = "/export/share/metainfo"
          METAINFO_FILE = "com.kagi.Orion.metainfo.xml"

          if len(sys.argv) != 3:
              print("usage: update-orion-browser.py <ostree> <nix>", file=sys.stderr)
              sys.exit(1)

          ostree, nix = sys.argv[1], sys.argv[2]

          if not os.path.exists(DERIVATION):
              print("error: run this script from the root of the flake", file=sys.stderr)
              sys.exit(1)

          with open(DERIVATION) as f:
              content = f.read()

          def find(pattern, description):
              match = re.search(pattern, content)
              if not match:
                  print(f"error: could not find {description} in derivation", file=sys.stderr)
                  sys.exit(1)
              return match.group(1)

          current_version = find(r'version = "([^"]+)"', "current version")
          current_commit = find(r'ostreeCommit = "([^"]+)"', "pinned OSTree commit")
          current_hash = find(r'outputHash = "([^"]+)"', "current output hash")

          workdir = tempfile.mkdtemp(prefix="update-orion-browser.")
          repo = os.path.join(workdir, "repo")

          def run_ostree(*arguments):
              result = subprocess.run(
                  [ostree, f"--repo={repo}"] + list(arguments),
                  capture_output=True,
                  text=True,
              )
              if result.returncode != 0:
                  print(f"error: ostree {' '.join(arguments)} failed:", file=sys.stderr)
                  print(result.stderr, file=sys.stderr)
                  shutil.rmtree(workdir, ignore_errors=True)
                  sys.exit(1)
              return result.stdout

          try:
              run_ostree("init", "--mode=archive-z2")
              run_ostree("remote", "add", "--no-gpg-verify", "orion", REMOTE_URL)

              print("Resolving the current commit for the Orion beta ref...")
              run_ostree("pull", "--commit-metadata-only", "orion", REMOTE_REF)
              log = run_ostree("log", f"orion:{REMOTE_REF}")

              match = re.search(r"^commit ([0-9a-f]{64})$", log, re.MULTILINE)
              if not match:
                  print("error: could not parse commit from ostree log", file=sys.stderr)
                  sys.exit(1)

              latest_commit = match.group(1)

              print(f"Current: {current_version} ({current_commit[:12]})")
              print(f"Latest:  {latest_commit[:12]}")

              if latest_commit == current_commit:
                  print("Already up to date.")
                  sys.exit(0)

              # The version lives only in the app's own AppStream metainfo file;
              # the repository's appstream2 ref carries no release versions.
              print("Fetching version metadata...")
              run_ostree(
                  "pull",
                  f"--subpath={METAINFO_SUBPATH}",
                  "orion",
                  f"{REMOTE_REF}@{latest_commit}",
              )

              metainfo_dir = os.path.join(workdir, "metainfo")
              run_ostree(
                  "checkout",
                  "--user-mode",
                  f"--subpath={METAINFO_SUBPATH}",
                  latest_commit,
                  metainfo_dir,
              )

              releases = ElementTree.parse(
                  os.path.join(metainfo_dir, METAINFO_FILE)
              ).getroot().find("releases")

              if releases is None or releases.find("release") is None:
                  print("error: no release entry in metainfo", file=sys.stderr)
                  sys.exit(1)

              latest_version = releases.find("release").get("version")
              print(f"Latest version: {latest_version}")

              print("Fetching content (this pulls the full application tree)...")
              run_ostree("pull", "--depth=0", "orion", f"{REMOTE_REF}@{latest_commit}")

              checkout = os.path.join(workdir, "checkout")
              run_ostree("checkout", "--user-mode", latest_commit, checkout)

              # An `ostree checkout --user-mode` here produces a tree identical
              # to the one the fixed-output derivation builds, so hashing it
              # directly avoids a throwaway build to discover the hash.
              result = subprocess.run(
                  [nix, "hash", "path", "--sri", "--type", "sha256", checkout],
                  capture_output=True,
                  text=True,
              )
              if result.returncode != 0:
                  print("error: could not hash the checkout:", file=sys.stderr)
                  print(result.stderr, file=sys.stderr)
                  sys.exit(1)

              new_hash = result.stdout.strip()
          finally:
              shutil.rmtree(workdir, ignore_errors=True)

          content = content.replace(
              f'version = "{current_version}"', f'version = "{latest_version}"', 1
          )
          content = content.replace(
              f'ostreeCommit = "{current_commit}"', f'ostreeCommit = "{latest_commit}"', 1
          )
          content = content.replace(
              f'outputHash = "{current_hash}"', f'outputHash = "{new_hash}"', 1
          )

          with open(DERIVATION, "w") as f:
              f.write(content)

          print(f"Updated {DERIVATION} from {current_version} to {latest_version}.")
          print("Stage the change with: git add pkgs/orion-browser/default.nix")
        '';
      in
      {
        update-actual-cli = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-actual-cli" ''
            exec ${pkgs.python3}/bin/python3 ${updateActualCliScript} \
              pkgs/actual-cli/default.nix \
              pkgs/actual-cli/package-lock.json \
              ${pkgs.nodejs}/bin/npm \
              ${pkgs.prefetch-npm-deps}/bin/prefetch-npm-deps \
              ${pkgs.nix}/bin/nix
          '');
        };

        update-deadbranch = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-deadbranch" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake deadbranch --version-regex 'v(.*)'
          '');
        };

        update-fastmail = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-fastmail" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake fastmail
          '');
        };

        update-fastmail-cli = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-fastmail-cli" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake fastmail-cli --version-regex 'v(.*)'
          '');
        };

        update-ds4 = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-ds4" ''
            exec ${pkgs.python3}/bin/python3 ${updateDs4Script}
          '');
        };

        update-fastmail-rules-cli = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-fastmail-rules-cli" ''
            exec ${pkgs.python3}/bin/python3 ${updateFastmailRulesCliScript}
          '');
        };

        update-h3c = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-h3c" ''
            exec ${pkgs.python3}/bin/python3 ${updateH3cScript}
          '');
        };

        update-freecad-mcp = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-freecad-mcp" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake freecad-mcp --version-regex 'v(.*)'
          '');
        };

        update-freecad-weekly = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-freecad-weekly" ''
            exec ${pkgs.python3}/bin/python3 ${updateFreecadWeeklyScript}
          '');
        };

        update-godot-dev = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-godot-dev" ''
            exec ${pkgs.python3}/bin/python3 ${updateGodotDevScript}
          '');
        };

        update-msty-studio = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-msty-studio" ''
            exec ${pkgs.python3}/bin/python3 ${updateMstyStudioScript}
          '');
        };

        update-orion-browser = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-orion-browser" ''
            exec ${pkgs.python3}/bin/python3 ${updateOrionBrowserScript} \
              ${pkgs.ostree}/bin/ostree \
              ${pkgs.nix}/bin/nix
          '');
        };

        update-osxphotos = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-osxphotos" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake osxphotos
          '');
        };

        update-strix-llama-cpp = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-strix-llama-cpp" ''
            exec ${pkgs.python3}/bin/python3 ${updateStrixLlamaCppScript}
          '');
        };

        update-textgen = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-textgen" ''
            exec ${pkgs.python3}/bin/python3 ${updateTextgenScript}
          '');
        };

        update-truenas-mcp = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-truenas-mcp" ''
            exec ${pkgs.nix-update}/bin/nix-update --flake truenas-mcp --version-regex 'v(.*)'
          '');
        };


        update-unsloth-desktop = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-unsloth-desktop" ''
            exec ${pkgs.python3}/bin/python3 ${updateUnslothDesktopScript}
          '');
        };

        update-vibe = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-vibe" ''
            exec ${pkgs.python3}/bin/python3 ${updateVibeScript}
          '');
        };

        update-whispering = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-whispering" ''
            exec ${pkgs.python3}/bin/python3 ${updateWhisperingScript}
          '');
        };

        update-wyoming-openai = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-wyoming-openai" ''
            exec ${pkgs.python3.withPackages (ps: [ ps.packaging ])}/bin/python3 ${updateWyomingOpenaiScript}
          '');
        };

        update-all = {
          type = "app";
          program = toString (pkgs.writeShellScript "update-all" ''
            failed=""

            for app in update-actual-cli update-deadbranch update-ds4 update-fastmail update-fastmail-cli update-fastmail-rules-cli update-freecad-mcp update-freecad-weekly update-godot-dev update-h3c update-msty-studio update-orion-browser update-osxphotos update-strix-llama-cpp update-textgen update-truenas-mcp update-unsloth-desktop update-vibe update-whispering update-wyoming-openai; do
              echo "=== Running $app ==="
              if nix run .#"$app"; then
                echo "=== $app completed successfully ==="
              else
                echo "=== $app failed ==="
                failed="$failed $app"
              fi
              echo ""
            done

            if [ -n "$failed" ]; then
              echo "The following updaters failed:$failed"
              exit 1
            else
              echo "All updaters completed successfully."
            fi
          '');
        };
      });
  };
}
