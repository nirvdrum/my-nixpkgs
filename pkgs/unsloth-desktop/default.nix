{
  lib,
  stdenv,
  stdenvNoCC,
  appimageTools,
  bubblewrap,
  buildFHSEnv,
  fetchurl,
  runCommand,
  makeWrapper,
  undmg,
  vulkan-loader,
  writeShellScript,
  zlib,
  zstd,
}:

let
  pname = "unsloth-desktop";
  version = "0.1.944-beta";
in

if stdenvNoCC.hostPlatform.isLinux then
  let
    src = fetchurl {
      url = "https://github.com/unslothai/unsloth/releases/download/v${version}/Unsloth-Desktop-Linux.AppImage";
      hash = "sha256-D3xlV7ZtsvLks+FNi0sdKnAki1CneNaBrxwTuH3CXbc=";
    };

    appimageContents = appimageTools.extract { inherit pname version src; };

    # The Python virtual environment the app builds under ~/.unsloth on first run
    # is created from a Nix-store interpreter, and the binary wheels it installs
    # there (NumPy, PyTorch, and everything downstream of them) expect the three
    # libraries below to come from the host the way they would on any ordinary
    # distribution. Nixpkgs patches glibc's loader to consult only the cache
    # inside its own store path, so neither the FHS environment's /usr/lib64 nor
    # its ld.so.conf is ever searched and LD_LIBRARY_PATH is the only way to
    # reach them.
    #
    # This is deliberately a narrow list of store paths rather than /usr/lib64:
    # the AppImage ships its own GTK, GLib, and WebKit stack, and putting the
    # whole FHS library directory ahead of those would replace the versions the
    # app was built and tested against.
    pythonWheelLibraries = lib.makeLibraryPath [
      stdenv.cc.cc.lib # Provides libstdc++.so.6 and libgcc_s.so.1.
      zlib
      zstd

      # The backend probes free VRAM for the Vulkan llama.cpp build by dlopening
      # the bundled libggml-vulkan.so from a short-lived Python subprocess, and
      # that pulls in libvulkan.so.1. The FHS environment does provide the
      # loader, but this interpreter cannot see /usr/lib64, so the probe fails
      # with "ggml-vulkan load failed" and the planner concludes the machine has
      # no GPUs at all. It then hands placement to llama.cpp's --fit at the full
      # requested context, which strands a layer on the CPU and costs roughly 3x
      # on generation. Inference itself is unaffected, since llama-server
      # resolves the loader from the FHS environment the ordinary way, so the
      # only symptom is a badly planned command line.
      vulkan-loader
    ];

    # The app's own launcher saves LD_LIBRARY_PATH into UNSLOTH_HOST_LD_LIBRARY_PATH
    # and then unsets it, so that host GTK, GLib, and WebKit libraries cannot come
    # ahead of the bundled ones. Its comment claims the value is handed back to the
    # processes it manages, but the Python backend it spawns is left with only the
    # saved copy under the other name, which nothing reads. That defeats anything
    # LD_LIBRARY_PATH is set to before launch, including the FHS environment's own
    # profile, so set the value the wheels need after the launcher has finished
    # clearing it instead. Upstream's isolation is largely preserved: libstdc++ and
    # zlib are not bundled at all, and libzstd is the only overlap, which the
    # bundled consumers reach through their own RUNPATHs anyway.
    patchedAppimageContents = runCommand "${pname}-${version}-patched" { } ''
      cp -r ${appimageContents} $out
      chmod -R u+w $out

      substituteInPlace $out/AppRun.wrapped \
        --replace-fail '# WebKitGTK resolves' 'export LD_LIBRARY_PATH="${pythonWheelLibraries}"

# WebKitGTK resolves'
    '';

    # The installer and the updater choose which PyTorch wheels to install from
    # the host's ROCm version, which they read from amd-smi, the version file
    # under /opt/rocm, hipconfig, dpkg, or rpm. None of those answers here: the
    # nixpkgs amd-smi reports "ROCm version: N/A" and the rest do not exist in
    # the FHS environment. With no version to go on, both fall back to CPU-only
    # PyTorch, and the app reports that its GPUs cannot be used. The ROCm wheels
    # bundle their own runtime, so the version is only ever used to pick an
    # index, and upstream caps any newer ROCm to this one anyway. Naming the
    # index outright is therefore equivalent to detection succeeding.
    #
    # This forces ROCm wheels on every Linux host, which is acceptable only
    # because every Linux machine this package is used on has an AMD GPU.
    torchIndexFamily = "rocm7.2";

    # The AppImage bundles a Tauri binary that dynamically loads its webview and
    # tray-icon stack from the host system rather than shipping it. None of these
    # libraries are in appimageTools' default FHS environment, so without them the
    # app exits at startup complaining about missing Linux libraries.
    fhsExtraPkgs = pkgs: [
      pkgs.webkitgtk_4_1 # Provides libwebkit2gtk-4.1 and libjavascriptcoregtk-4.1.
      pkgs.libsoup_3

      # libsoup 3 links against nghttp2 for its HTTP/2 support, but only its
      # "out" output lands in the FHS environment while the shared library
      # lives in the separate "lib" output, so it has to be requested
      # explicitly. Without it the main binary fails to start at all, since
      # libsoup is one of its direct dependencies.
      pkgs.nghttp2.lib
      pkgs.libayatana-appindicator

      # Anything that resolves libraries out of the FHS environment rather than
      # from a RUNPATH needs the C++ runtime, which appimageTools' default
      # environment does not include. The Python wheels installed under
      # ~/.unsloth get their copy from pythonWheelLibraries above instead, since
      # a Nix-store interpreter never searches /usr/lib64 at all.
      pkgs.stdenv.cc.cc.lib

      # WebKitGTK and libsoup get TLS support solely from glib-networking's GIO
      # module. Without it there is no TLS backend at all, so every HTTPS request
      # the webview makes fails while plain HTTP to the local backend keeps
      # working. The visible symptom is an app that starts fine but never
      # populates the model list and returns nothing for model searches, since
      # those are fetched by the frontend directly rather than through Python.
      pkgs.glib-networking

      # glib-networking's libproxy module links against a libcurl built with
      # OpenSSL, but the only libcurl otherwise present is the GnuTLS flavour,
      # so the module fails to load with a CURL_OPENSSL_4 version error. That is
      # not fatal, since it only costs proxy autodetection rather than TLS, but
      # it puts a misleading library error on stderr on every launch.
      pkgs.curl

      # The launcher only switches to the host WebKitGTK above when a probe
      # finds GStreamer's autoaudiosink element, which lives in the "good"
      # plugin set rather than the base and ugly sets appimageTools already
      # provides. Without it the probe fails and the launcher falls back to the
      # bundled WebKit, which cannot start inside this environment at all
      # because it finds no libgpg-error. See GST_PLUGIN_SYSTEM_PATH in the
      # profile below for how GStreamer is pointed at these plugins.
      pkgs.gst_all_1.gst-plugins-good

      # The planner that builds each llama-server command line probes free VRAM
      # through nvidia-smi, then amd-smi, then torch. With amd-smi missing it
      # reaches the torch fallback, which knows only what the backend process's
      # own allocator holds, so the context size and offload split get chosen
      # against a figure that ignores any llama-server already resident on the
      # card. Installing it also drops an "amd-smi not found on PATH" warning
      # from every launch and lets the app's AMD monitoring poll real
      # utilisation figures.
      #
      # Note that this does not correct the VRAM number the UI displays. That
      # one comes from torch.cuda.memory_allocated inside the backend process,
      # which by construction cannot see a GGUF model held by a separate
      # llama.cpp process, and so reads near zero however full the card is.
      pkgs.rocmPackages.amdsmi

      # The backend also runs rocminfo to detect the GPU architecture, and
      # falls back to guessing when it is missing ("Could not detect ROCm GPU
      # architecture"). The guess has been right so far, but the warning is
      # logged on every launch and the real answer is cheap to provide.
      pkgs.rocmPackages.rocminfo

      # Triton, which Unsloth relies on for its GPU kernels, compiles a small C
      # extension for its AMD driver at runtime and looks for clang, gcc, or cc
      # on PATH to do so. Nothing else in the FHS environment provides one, so
      # any code path that reaches Triton, such as text-to-speech generation,
      # fails with "Failed to find C compiler" on a host without a system-wide
      # compiler. The extension is built against the venv interpreter's own
      # headers and the HIP runtime shipped in the ROCm wheels, so the wrapper
      # compiler from nixpkgs is sufficient.
      pkgs.gcc

      # The installer creates its venv from the first Python 3.13 that uv
      # finds and then reuses that interpreter for good. Picked up from the
      # host, that is a fixed store path whose glibc stops matching the system
      # as soon as nixpkgs moves to a newer one. The backend's processes then
      # cannot load the host's Mesa Vulkan driver, which needs the newer glibc,
      # so the Vulkan VRAM probe finds no devices and aborts with a core dump
      # every few seconds. A venv created from this /usr/bin/python3.13
      # instead records that path, which always resolves to the interpreter
      # built alongside the system's Mesa.
      pkgs.python313
    ];

    # The installer also links an `unsloth` command into ~/.local/bin, but its
    # shebang names the venv's interpreter, which is either a store path that
    # disappears on the next garbage collection or /usr/bin/python3.13, which
    # exists only inside the FHS environment. Even when it does start, the
    # wheels it imports cannot find the libraries in pythonWheelLibraries. This
    # runs the same entry point inside an FHS environment that matches the one
    # the app's own backend sees, so the CLI behaves exactly as the backend does.
    unslothCli = buildFHSEnv (
      appimageTools.defaultFhsEnvArgs
      // {
        pname = "unsloth";
        inherit version;

        targetPkgs = pkgs: appimageTools.defaultFhsEnvArgs.targetPkgs pkgs ++ fhsExtraPkgs pkgs;

        runScript = writeShellScript "unsloth" ''
          cli="$HOME/.unsloth/studio/unsloth_studio/bin/unsloth"
          if [ ! -x "$cli" ]; then
            echo "unsloth: $cli not found; launch ${pname} once to finish installing Unsloth Studio." >&2
            exit 1
          fi

          export LD_LIBRARY_PATH="${pythonWheelLibraries}"
          export UNSLOTH_TORCH_INDEX_FAMILY="${torchIndexFamily}"
          exec "$cli" "$@"
        '';
      }
    );
  in
  appimageTools.wrapAppImage {
    inherit pname version;

    # wrapAppImage runs whatever directory it is handed here, so this is where
    # the patched copy of the extracted AppImage is substituted for the original.
    src = patchedAppimageContents;

    extraPkgs = fhsExtraPkgs;

    # Exporting LD_LIBRARY_PATH here covers everything that runs inside the FHS
    # environment before the AppImage's own launcher takes over; the launcher
    # then clears the variable, which is why the libraries the Python backend
    # needs are re-exported from the patched AppRun.wrapped above rather than
    # from here.
    #
    # GIO looks for modules in the directory compiled into the glib it was built
    # against, which is a Nix store path rather than the FHS environment's
    # /usr/lib64/gio/modules, so glib-networking would go unfound even though it
    # is installed. The host also exports GIO_EXTRA_MODULES pointing at its own
    # dconf and gvfs modules, which is inherited here, so prepend rather than
    # overwrite to leave those working.
    #
    # The backend runs Python and Terminal tool calls in a bubblewrap sandbox
    # only if it trusts the bwrap it finds, and that check wants every file and
    # directory involved to be owned by root. Inside the FHS environment's user
    # namespace, host root is unmapped and shows up as the overflow uid, so no
    # bwrap is ever trusted and tool calls quietly fall back to the backend's
    # weaker software safeguards. Upstream accepts an explicitly pinned bwrap in
    # that case, and nesting one inside the FHS environment works without any
    # extra privileges.
    #
    # GStreamer, like GIO, only searches the plugin directory compiled into its
    # own store path, so it never sees the FHS environment's
    # /usr/lib64/gstreamer-1.0 unless told to. The launcher unsets the
    # GST_PLUGIN_SYSTEM_PATH_1_0 its bundled-runtime hook exports before running
    # the host WebKit, but GStreamer falls back to the unsuffixed name when the
    # suffixed one is absent, and nothing in the launcher touches that one. In
    # bundled mode the hook's suffixed value still takes precedence.
    profile = ''
      export LD_LIBRARY_PATH="/usr/lib64''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export GIO_EXTRA_MODULES="/usr/lib64/gio/modules''${GIO_EXTRA_MODULES:+:$GIO_EXTRA_MODULES}"
      export GST_PLUGIN_SYSTEM_PATH="/usr/lib64/gstreamer-1.0"
      export UNSLOTH_BWRAP_PATH="${bubblewrap}/bin/bwrap"
      export UNSLOTH_TORCH_INDEX_FAMILY="${torchIndexFamily}"
    '';

    extraInstallCommands = ''
      install -Dm444 ${appimageContents}/Unsloth.desktop \
        $out/share/applications/${pname}.desktop
      substituteInPlace $out/share/applications/${pname}.desktop \
        --replace-fail 'Exec=unsloth-studio %u' 'Exec=${pname} %u'
      cp -r ${appimageContents}/usr/share/icons $out/share/

      ln -s ${unslothCli}/bin/unsloth $out/bin/unsloth
    '';

    meta = {
      description = "Native desktop app for running and training LLMs and diffusion models locally";
      homepage = "https://unsloth.ai";
      license = lib.licenses.asl20;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = pname;
    };
  }
else
  stdenvNoCC.mkDerivation {
    inherit pname version;

    # Stdenv's default Darwin fixup phase ad-hoc (re-)signs individual
    # Mach-O files it finds under $out. Disable that so our own bundle-wide
    # codesign call in postFixup below is the only signing that happens.
    dontCodeSign = true;

    src = fetchurl {
      url = "https://github.com/unslothai/unsloth/releases/download/v${version}/Unsloth-Desktop-MacOS.dmg";
      hash = "sha256-wzoFXr+I7Lw4rCZ9tl2daV7fGQwJQMxmW0mN3rxgLkw=";
    };

    nativeBuildInputs = [ makeWrapper undmg ];

    sourceRoot = ".";

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -r *.app "$out/Applications/"
      mkdir -p "$out/bin"

      # The app finds its bundled resources, including the install.sh that its
      # repair feature runs, relative to the path it was executed from. macOS
      # reports a symlink's own path there, so linking to the executable makes
      # that lookup fail. The wrapper executes the path inside the bundle.
      makeWrapper "$out/Applications/Unsloth.app/Contents/MacOS/unsloth-studio" "$out/bin/${pname}"
      runHook postInstall
    '';

    # Stdenv's own fixupPhase rewrites the shebang of the bundled
    # Contents/Resources/install.sh to an absolute nix store path, which
    # mutates a file the app's original Developer ID signature has already
    # sealed. Signing in installPhase would just get invalidated by that
    # later mutation, so re-sign ad hoc in postFixup instead, after every
    # other fixup step has finished touching the bundle. Ad hoc is sufficient
    # since this only needs to satisfy Gatekeeper's signature-presence check
    # for local execution, not third-party distribution.
    postFixup = ''
      /usr/bin/codesign --force --deep --sign - "$out/Applications/Unsloth.app"
    '';

    meta = {
      description = "Native desktop app for running and training LLMs and diffusion models locally";
      homepage = "https://unsloth.ai";
      license = lib.licenses.asl20;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "aarch64-darwin" ];
      mainProgram = pname;
    };
  }
