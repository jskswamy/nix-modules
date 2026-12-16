# Provide antigravity-cli (Google's Go-based TUI agent client) from Google's
# official pre-built binaries instead of nixpkgs, which lags upstream's
# release cadence.
_final: prev: let
  version = "1.5.31";
  buildId = "6688508300099584";
  wholeVersion = "${version}-${buildId}";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-ICAHXNmJFbZOnb6yNErXdOaxEZtWhHO0kulMeUPyUk2A0vmzH2hbHBqE5V2JyGSNnvjcayUiG9Pjlot7Afznaw==";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-AsDRunOo8Lj1lxRj2BiKrU+aIc8p0Vm5DsDz8hZuTsu4lDc0s9vUwpJV94gutSTd3nf6vYK+MFM057cJPtXc9A==";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-uaxVGNEXqDoueFqdjoL5I6O5D8K6v0EvzpDTdNgmJ6G0DjtUiWQg5wsssuy92SuoPxSxQAylQ9N32hreNDe7mw==";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-HZNW8BEE9DrYUQCa0K/Sjt+Qn+jj0hdGlxSEGkTjj3iGF0aPpGmQuVpT0+Vrf+NgK3bch4E2QhXd1tSYzRUnuQ==";
    };
  };

  src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");
in {
  antigravity-cli = prev.stdenvNoCC.mkDerivation {
    pname = "antigravity-cli";
    inherit version;

    inherit src;

    sourceRoot = ".";

    nativeBuildInputs = prev.lib.optionals prev.stdenvNoCC.hostPlatform.isElf [
      prev.autoPatchelfHook
    ];

    dontConfigure = true;
    dontBuild = true;
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    installPhase = ''
      runHook preInstall

      install -Dm755 antigravity $out/bin/agy
      ln -s agy $out/bin/antigravity

      runHook postInstall
    '';

    meta = with prev.lib; {
      description = "Google's Go-based terminal user interface (TUI) agent client";
      homepage = "https://antigravity.google";
      mainProgram = "agy";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
