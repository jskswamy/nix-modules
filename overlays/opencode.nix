# Use upstream V2 binaries: nixpkgs still packages V1.
_final: prev: let
  version = "2.4.3";
  sources = {
    aarch64-darwin = prev.fetchzip {
      url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-darwin-arm64.zip";
      stripRoot = false;
      hash = "sha256-1B2MLGExwPeBgNx+HKuufQb156kV5EsloyUE2Bf6ZWY=";
    };
    x86_64-darwin = prev.fetchzip {
      url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-darwin-x64-baseline.zip";
      stripRoot = false;
      hash = "sha256-dtYVn/Jj1Js91Lg7Inx/JMl1xdwCqpt98ew8BTofxUU=";
    };
    x86_64-linux = prev.fetchzip {
      url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-linux-x64-baseline-musl.tar.gz";
      stripRoot = false;
      hash = "sha256-z+ghYbq/OnsXEM7w7OP95y8gyiv0EA8t4Ws0lR/j3Go=";
    };
    aarch64-linux = prev.fetchzip {
      url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-linux-arm64-musl.tar.gz";
      stripRoot = false;
      hash = "sha256-GOdly6sat4eR1zL4rnQy+kp+XB6ZhJil3I4gSruDWP8=";
    };
  };
in {
  opencode = prev.stdenvNoCC.mkDerivation {
    pname = "opencode";
    inherit version;
    src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");
    dontUnpack = true;
    dontFixup = prev.stdenv.hostPlatform.isDarwin;
    nativeBuildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isElf [prev.autoPatchelfHook];
    installPhase = ''
      runHook preInstall
      install -Dm755 $src/opencode $out/bin/opencode
      runHook postInstall
    '';
    meta = with prev.lib; {
      description = "AI coding agent built for the terminal";
      homepage = "https://opencode.ai";
      license = licenses.mit;
      mainProgram = "opencode";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
