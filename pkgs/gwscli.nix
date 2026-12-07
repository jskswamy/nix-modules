# Provide gwscli (Google's official Google Workspace CLI for humans and AI
# agents) from Google's pre-built binaries, as it is not yet in nixpkgs.
#
# Note: dl.google.com/workspace-cli serves floating (unversioned) URLs per
# platform; refresh the SRI hashes and version below when upstream publishes
# a new release.
_final: prev: let
  version = "1.0.6.1026726559";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_silicon/gwscli";
      hash = "sha256-Cpxu6ng6LJEaV2dywCJIhIpfRGv8dztouaUoIklfjEE=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_intel/gwscli";
      hash = "sha256-on2hou2GQ/Pz5pX6cc9lyMi76dVVLKntCwx+qx1vi74=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux/gwscli";
      hash = "sha256-RDpJBcUh3xhISAX+bnicAqv3lDW0rI/qMhnrOjEVsdU=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux_arm64/gwscli";
      hash = "sha256-vNcEIQEwomllSaZsjfh5mzfOLqi5aNXWOc6BM5xUKYU=";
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
