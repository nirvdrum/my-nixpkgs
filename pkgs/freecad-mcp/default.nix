{
  lib,
  fetchFromGitHub,
  python3Packages,
  writableTmpDirAsHomeHook,
}:

# FreeCAD MCP has two halves that run in separate Python environments. The MCP
# server is an ordinary Python application, built here from source. The addon
# runs inside FreeCAD's own interpreter and exposes the XML-RPC endpoint the
# server talks to. FreeCAD only loads addons from its user data directory, so
# the addon is shipped as plain files under share/ for the user's configuration
# to link into place.
let
  py = python3Packages;
in
py.buildPythonApplication (finalAttrs: {
  pname = "freecad-mcp";
  version = "0.1.35";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "neka-nat";
    repo = "freecad-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-A2iSA6ZX8TKNAX3M+8l+W3u3FtZxNnJGlhY5AxRx9us=";
  };

  build-system = [ py.hatchling ];

  dependencies = [
    py.anyio
    py.certifi
    py.mcp
    py.pydantic
    py.pyjwt
    py.validators
  ]
  ++ py.mcp.optional-dependencies.cli;

  nativeCheckInputs = [
    py.pytestCheckHook
    # The headless runner prepares its scripts under the home directory.
    writableTmpDirAsHomeHook
  ];

  disabledTests = [
    # This test launches the server through the MCP stdio client, which starts
    # the child with a filtered environment. That drops the PYTHONPATH the
    # build sandbox relies on, so the child cannot import its dependencies.
    "test_stdio_client_receives_error_flags_and_original_content"

    # This test looks for the console script in the Python interpreter's own
    # scripts directory. Nix installs it into this package's output instead,
    # so the lookup can never succeed here.
    "test_cli_discovers_document_tools_without_freecad"
  ];

  pythonImportsCheck = [ "freecad_mcp" ];

  postInstall = ''
    mkdir -p $out/share/freecad-mcp
    cp -r addon/FreeCADMCP $out/share/freecad-mcp/FreeCADMCP
  '';

  meta = {
    description = "MCP server for creating, editing, and inspecting FreeCAD models from an LLM";
    homepage = "https://github.com/neka-nat/freecad-mcp";
    license = lib.licenses.mit;
    mainProgram = "freecad-mcp";
    platforms = lib.platforms.unix;
  };
})
