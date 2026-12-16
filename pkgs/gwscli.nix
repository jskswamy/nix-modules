# Provide gwscli (Google's official Google Workspace CLI for humans and AI
# agents) from Google's pre-built binaries, as it is not yet in nixpkgs.
#
# Note: dl.google.com/workspace-cli serves floating (unversioned) URLs per
# platform; refresh the SRI hashes and version below when upstream publishes
# a new release.
_final: prev: let
  version = "1.0.21.1044502611";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_silicon/gwscli";
      hash = "sha256-YOHU1CyLLJwzUkkKqY9oi6mqauUARckUIYf3zkUo128=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_intel/gwscli";
      hash = "sha256-YZGwEQbMZWt3YbahpIWJf2izQl6DYtBt60IKnbHvPUc=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux/gwscli";
      hash = "sha256-f1Ph42dUeLXsVRxBcds+t1a8qaPNaLFAw8oUxDTdZgQ=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux_arm64/gwscli";
      hash = "sha256-0PwgTx1U11aipz+5S5oQa4m80NeOTRDbOmvaqQYgxV8=";
    };
  };

  src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");
in {
  gwscli = prev.stdenvNoCC.mkDerivation {
    pname = "gwscli";
    inherit version;

    inherit src;

    nativeBuildInputs = prev.lib.optionals prev.stdenvNoCC.hostPlatform.isElf [
      prev.autoPatchelfHook
    ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/gwscli
      runHook postInstall
    '';

    meta = with prev.lib; {
      description = "Google's official Google Workspace CLI built for humans and AI agents";
      homepage = "https://dl.google.com/workspace-cli/README.md";
      mainProgram = "gwscli";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
