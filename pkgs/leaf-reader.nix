# Provide leaf-reader (DeepanshuMishraa/leaf) using pre-built release tarballs
# from upstream GitHub releases.
# https://github.com/DeepanshuMishraa/leaf
_final: prev: let
  version = "0.21.1";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://github.com/DeepanshuMishraa/leaf/releases/download/v${version}/leaf-aarch64-apple-darwin.tar.gz";
      hash = "sha256-uGUxPn2T95I4ioc1j9mwkdt0Nf56/3aRX7pgnjDpBWQ=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://github.com/DeepanshuMishraa/leaf/releases/download/v${version}/leaf-x86_64-apple-darwin.tar.gz";
      hash = "sha256-cu/Hjy9s7zMs3KC6DUJIbWepbBeYab9od0gF8CXTr8M=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://github.com/DeepanshuMishraa/leaf/releases/download/v${version}/leaf-aarch64-unknown-linux-gnu.tar.gz";
      hash = "sha256-XLeaSMw/pGVWBfRl1PHHVE67/kBQalCRGDgvALKXazY=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://github.com/DeepanshuMishraa/leaf/releases/download/v${version}/leaf-x86_64-unknown-linux-gnu.tar.gz";
      hash = "sha256-BPk0IyVJeg3KH3E9+ddOEhGxFJCkmPyQm3EBAe0FH1Y=";
    };
  };

  rexPlugin = prev.fetchurl {
    url = "https://raw.githubusercontent.com/DeepanshuMishraa/leaf/v${version}/lua/leaf/init.lua";
    hash = "sha256-5ep/IQPuhl5/z/81WtqFfO2BMf9fzrKtkv1+VSEDtG4=";
  };

  src =
    sources.${prev.stdenv.hostPlatform.system}
    or (throw "Unsupported system for leaf-reader: ${prev.stdenv.hostPlatform.system}");
in {
  leaf-reader = prev.stdenv.mkDerivation {
    pname = "leaf-reader";
    inherit version src;

    sourceRoot = ".";
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    nativeBuildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isElf [
      prev.autoPatchelfHook
    ];

    buildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isElf [
      prev.alsa-lib
      prev.stdenv.cc.cc.lib
    ];

    installPhase = ''
      runHook preInstall
      install -Dm755 leaf $out/bin/leaf
      install -Dm644 ${rexPlugin} $out/share/leaf/rex/init.lua
      if [ -f LICENSE.assimp ]; then
        install -Dm644 LICENSE.assimp $out/share/doc/leaf/LICENSE.assimp
      fi
      runHook postInstall
    '';

    meta = with prev.lib; {
      description = "Read PDFs, Markdown, office files and web articles in the terminal, review diffs and PRs";
      homepage = "https://github.com/DeepanshuMishraa/leaf";
      license = licenses.mit;
      mainProgram = "leaf";
      platforms = ["aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux"];
    };
  };
}
