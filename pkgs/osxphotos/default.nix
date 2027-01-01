{
  lib,
  stdenv,
  darwin,
  exiftool,
  fetchpatch2,
  fetchPypi,
  python3Packages,
  writableTmpDirAsHomeHook,
}:

# nixpkgs has osxphotos as a Python module, but marks it broken on macOS because
# it lacks the macOS-only libraries osxphotos needs there. Those are the author's
# companion libraries and a number of PyObjC framework bindings, which are
# defined here rather than as separate packages since nothing else uses them.
let
  py = python3Packages;

  # Every PyObjC binding is built from the same source tree as pyobjc-core, so
  # these always match the version of the bindings that nixpkgs does provide.
  mkFramework =
    {
      name,
      dependencies ? [ ],
    }:
    py.buildPythonPackage (finalAttrs: {
      pname = "pyobjc-framework-${name}";
      pyproject = true;

      inherit (py.pyobjc-core) version src;

      sourceRoot = "${finalAttrs.src.name}/pyobjc-framework-${name}";

      # This makes the build find the macOS tools through PATH.
      inherit (py.pyobjc-framework-Cocoa) patches;

      build-system = [ py.setuptools ];

      nativeBuildInputs = [
        darwin.DarwinTools # sw_vers
      ];

      buildInputs = [ darwin.libffi ];

      dependencies = [
        py.pyobjc-core
        py.pyobjc-framework-Cocoa
      ]
      ++ dependencies;

      env.NIX_CFLAGS_COMPILE = toString [
        "-I${darwin.libffi.dev}/include"
        "-Wno-error=unused-command-line-argument"
      ];

      pythonImportsCheck = [ name ];

      meta = {
        description = "PyObjC wrappers for the ${name} framework on macOS";
        homepage = "https://github.com/ronaldoussoren/pyobjc";
        license = lib.licenses.mit;
        platforms = lib.platforms.darwin;
      };
    });

  appleScriptKit = mkFramework { name = "AppleScriptKit"; };
  appleScriptObjC = mkFramework { name = "AppleScriptObjC"; };
  contacts = mkFramework { name = "Contacts"; };
  coreLocation = mkFramework { name = "CoreLocation"; };
  coreML = mkFramework { name = "CoreML"; };
  fsEvents = mkFramework { name = "FSEvents"; };
  metal = mkFramework { name = "Metal"; };
  photos = mkFramework { name = "Photos"; };
  scriptingBridge = mkFramework { name = "ScriptingBridge"; };
  uniformTypeIdentifiers = mkFramework { name = "UniformTypeIdentifiers"; };

  coreServices = mkFramework {
    name = "CoreServices";
    dependencies = [ fsEvents ];
  };

  vision = mkFramework {
    name = "Vision";
    dependencies = [
      coreML
      py.pyobjc-framework-Quartz
    ];
  };

  py-applescript = py.buildPythonPackage rec {
    pname = "py-applescript";
    version = "1.0.3";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-+iLJVfwls9JOA+ZoJbNqchiX7A2bbOGFpNF34tHs+ms=";
    };

    build-system = [ py.setuptools ];

    dependencies = [
      py.pyobjc-core
      appleScriptKit
      appleScriptObjC
    ];

    pythonImportsCheck = [ "applescript" ];

    meta = {
      description = "Python wrapper for NSAppleScript";
      homepage = "https://github.com/rdhyee/py-applescript";
      license = lib.licenses.publicDomain;
      platforms = lib.platforms.darwin;
    };
  };

  # nixpkgs marks this broken on macOS only because it lacks these bindings.
  utitools = py.utitools.overridePythonAttrs (old: {
    dependencies = [
      py.pyobjc-core
      coreServices
      uniformTypeIdentifiers
    ];

    meta = old.meta // {
      broken = false;
    };
  });

  cgmetadata = py.buildPythonPackage rec {
    pname = "cgmetadata";
    version = "0.2.0";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-9oBdyxB77Rxzaz8IacBDY3/9j4lWubx7Teaqbih29c8=";
    };

    # nixpkgs has a newer major version of flit than upstream allows. Flit's
    # release notes say that raising the limit is enough for projects that, like
    # this one, declare their metadata in the standard [project] table.
    postPatch = ''
      substituteInPlace pyproject.toml \
        --replace-fail 'flit_core >=3.2,<4' 'flit_core >=3.2,<5'
    '';

    build-system = [ py.flit-core ];

    # Upstream lists this build tool as a runtime dependency but never uses it.
    pythonRemoveDeps = [ "wheel" ];

    dependencies = [
      coreLocation
      py.pyobjc-core
      py.pyobjc-framework-AVFoundation
      py.pyobjc-framework-Quartz
      py.rich
      utitools
      py.wurlitzer
    ];

    pythonImportsCheck = [ "cgmetadata" ];

    meta = {
      description = "Read and write image metadata on macOS using native frameworks";
      homepage = "https://github.com/RhetTbull/cgmetadata";
      license = lib.licenses.mit;
      platforms = lib.platforms.darwin;
    };
  };

  makelive = py.buildPythonPackage rec {
    pname = "makelive";
    version = "0.7.0";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-0fRHTE1/S8b77S/LwmcrtJMh/wMaw4Z7f+sr/P5qD5M=";
    };

    # nixpkgs has a newer major version of flit than upstream allows. Flit's
    # release notes say that raising the limit is enough for projects that, like
    # this one, declare their metadata in the standard [project] table.
    postPatch = ''
      substituteInPlace pyproject.toml \
        --replace-fail 'flit_core >=3.2,<4' 'flit_core >=3.2,<5'
    '';

    build-system = [ py.flit-core ];

    # Upstream lists this build tool as a runtime dependency but never uses it.
    pythonRemoveDeps = [ "wheel" ];

    dependencies = [
      cgmetadata
      py.click
      contacts
      coreLocation
      py.pyobjc-core
      py.pyobjc-framework-AVFoundation
      py.pyobjc-framework-Quartz
      py.wurlitzer
    ];

    pythonImportsCheck = [ "makelive" ];

    meta = {
      description = "Create Live Photos from an image and a video";
      homepage = "https://github.com/RhetTbull/makelive";
      license = lib.licenses.mit;
      platforms = lib.platforms.darwin;
    };
  };

  osxmetadata = py.buildPythonPackage rec {
    pname = "osxmetadata";
    version = "1.4.1";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-HjOTXYd3+WgIonQtQwZMnWZyFI/wsZ9XE2KcLeH6t5U=";
    };

    build-system = [ py.hatchling ];

    # Upstream lists this build tool as a runtime dependency but never uses it.
    pythonRemoveDeps = [ "wheel" ];

    # nixpkgs has a newer major version of bitstring than upstream allows. That
    # version swapped the two arguments of overwrite(), so they are passed by
    # name, which works with either version.
    postPatch = ''
      substituteInPlace osxmetadata/finder_info.py \
        --replace-fail 'overwrite(bit, _k' 'overwrite(bs=bit, pos=_k' \
        --replace-fail 'overwrite(bits, _k' 'overwrite(bs=bits, pos=_k'
    '';

    pythonRelaxDeps = [ "bitstring" ];

    dependencies = [
      appleScriptKit
      appleScriptObjC
      py.bitstring
      py.click
      coreServices
      py-applescript
      py.pyobjc-core
      py.pyobjc-framework-AVFoundation
      py.pyobjc-framework-CoreMedia
      py.pyobjc-framework-Quartz
      scriptingBridge
      py.xattr
    ];

    # The tests need Spotlight to index the files they create, which it does not
    # do in build directories.
    doCheck = false;

    pythonImportsCheck = [ "osxmetadata" ];

    meta = {
      description = "Read and write metadata, such as Finder tags and comments, of macOS files";
      homepage = "https://github.com/RhetTbull/osxmetadata";
      license = lib.licenses.mit;
      platforms = lib.platforms.darwin;
    };
  };

  photoscript = py.buildPythonPackage rec {
    pname = "photoscript";
    version = "0.6.1";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-FHGylNAU6sPo4dvf87Pik8XsWDPTa7PYTrrtFMKGmq8=";
    };

    build-system = [ py.setuptools ];

    # nixpkgs has a newer major version than upstream allows.
    pythonRelaxDeps = [ "tenacity" ];

    dependencies = [
      appleScriptKit
      appleScriptObjC
      py-applescript
      py.pyobjc-core
      py.pyobjc-framework-Cocoa
      py.tenacity
    ];

    pythonImportsCheck = [ "photoscript" ];

    meta = {
      description = "Automate the macOS Photos app from Python";
      homepage = "https://github.com/RhetTbull/PhotoScript";
      license = lib.licenses.mit;
      platforms = lib.platforms.darwin;
    };
  };
in
py.buildPythonApplication (finalAttrs: {
  pname = "osxphotos";
  version = "0.78.3";
  pyproject = true;

  # The GitHub repository carries test photo libraries that make its archive
  # about 1.5 GB, whereas the source distribution is under 3 MB.
  src = fetchPypi {
    inherit (finalAttrs) pname version;
    hash = "sha256-JtROODtnVZULGFSlysUoxxk380Do53nHQNS9eNl4ICY=";
  };

  patches = [
    # Without this, a crafted file name can run arbitrary commands through
    # ExifTool. Remove it once a release after 0.78.3 includes the fix.
    (fetchpatch2 {
      name = "CVE-2026-151931.patch";
      url = "https://github.com/RhetTbull/osxphotos/commit/a26af51168f7fb4c9eba50aeff7673182556536f.patch?full_index=1";
      hash = "sha256-dW14Xd1ASzxsO7r+W3nwMEfRRbKW4Y0dfTA1zK+GobA=";
    })
  ];

  # These prebuilt libraries are only loaded by upstream's standalone
  # executables, never by a regular Python installation.
  postPatch = ''
    rm osxphotos/lib/*.dylib
  '';

  build-system = [ py.setuptools ];

  # nixpkgs has a newer release of whenever and an older one of objexplore than
  # upstream allows.
  pythonRelaxDeps = [
    "objexplore"
    "whenever"
  ];

  dependencies = [
    py.beautifulsoup4
    py.bitmath
    py.bpylist2
    py.click
    py.mako
    py.markdown2
    py.more-itertools
    py.objexplore
    py.packaging
    py.pathvalidate
    py.pip
    py.psutil
    py.ptpython
    py.pytimeparse2
    py.pyyaml
    py.requests
    py.rich
    py.rich-theme-manager
    py.shortuuid
    py.strpdatetime
    py.tenacity
    py.textx
    py.toml
    py.tzdata
    py.whenever
    py.wrapt
    py.wurlitzer
    py.xdg-base-dirs
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    py.utitools
  ]
  ++ lib.optionals stdenv.hostPlatform.isDarwin [
    appleScriptKit
    appleScriptObjC
    cgmetadata
    coreServices
    py.mac-alias
    makelive
    metal
    osxmetadata
    photos
    photoscript
    py.pyobjc-core
    py.pyobjc-framework-AVFoundation
    py.pyobjc-framework-Cocoa
    py.pyobjc-framework-Quartz
    utitools
    vision
  ];

  # ExifTool is needed by options such as --exiftool. It is added at the end of
  # PATH so that a version the user installed takes precedence.
  makeWrapperArgs = [
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath [ exiftool ])
  ];

  # The source distribution omits the photo libraries that the test suite needs.
  doCheck = false;

  nativeBuildInputs = [ writableTmpDirAsHomeHook ];

  pythonImportsCheck = [ "osxphotos" ];

  meta = {
    description = "Export photos from Apple's macOS Photos app and query the Photos library database";
    homepage = "https://github.com/RhetTbull/osxphotos";
    changelog = "https://github.com/RhetTbull/osxphotos/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = lib.licenses.mit;
    mainProgram = "osxphotos";
    platforms = lib.platforms.unix;
  };
})
