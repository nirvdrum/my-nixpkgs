{
  lib,
  buildGo127Module,
  fetchFromGitHub,
}:

buildGo127Module (finalAttrs: {
  pname = "truenas-mcp";
  version = "1.0.2";

  src = fetchFromGitHub {
    owner = "truenas";
    repo = "truenas-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-nHCjgoIcY2BanTnJUZ3jPF0dZmEJw79M9ihQDLvCcVQ=";
  };

  vendorHash = "sha256-MT2ExeKXklD1A0OsPoH3e9we3A8OY7i9UzB0wDhCBIE=";

  subPackages = [ "cmd/truenas-mcp" ];

  ldflags = [
    "-s"
    "-w"
    "-X main.Version=${finalAttrs.version}"
  ];

  postInstall = ''
    install -Dm444 docs/examples.md -t $out/share/doc/${finalAttrs.pname}
    install -Dm444 docs/full-features.md -t $out/share/doc/${finalAttrs.pname}
    install -Dm444 claude_desktop_config.example.json -t $out/share/doc/${finalAttrs.pname}
  '';

  meta = {
    description = "MCP server for monitoring and managing a TrueNAS system via an LLM";
    homepage = "https://github.com/truenas/truenas-mcp";
    license = lib.licenses.gpl3Only;
    mainProgram = "truenas-mcp";
    platforms = lib.platforms.unix;
  };
})
