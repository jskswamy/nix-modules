# Provide gwscli (Google's official Google Workspace CLI for humans and AI
# agents) from Google's pre-built binaries, as it is not yet in nixpkgs.
#
# Note: dl.google.com/workspace-cli serves floating (unversioned) URLs per
# platform; refresh the SRI hashes and version below when upstream publishes
# a new release.
_final: prev: let
  version = "1.0.24.1047115588";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_silicon/gwscli";
      hash = "sha256-opM0HOKm5L3n3eA6uff5TkoZgbdXjpASOGTqniLOcRc=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/macos_intel/gwscli";
      hash = "sha256-nzbfdBmasDmdR1PgNrwxr7xwT+IzmxZynfQwrX0+oPg=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux/gwscli";
      hash = "sha256-DfUjBIlJinOYP94/FnEGjoAb7iHvk/xk3G4YbJAvAVA=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://dl.google.com/workspace-cli/linux_arm64/gwscli";
      hash = "sha256-700lZci+ZOGKx9BWAdlqzhIHXfKBrPalXlW0jlSJ+84=";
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
