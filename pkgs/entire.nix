# Override entire to latest version using pre-built binaries
_final: prev: let
  entireVersion = "0.13.5";

  sources = {
    aarch64-darwin = prev.fetchzip {
      url = "https://github.com/entireio/cli/releases/download/v${entireVersion}/entire_darwin_arm64.tar.gz";
      hash = "sha256-K39vOmoMXD3snOKCbGpUjETERlqpDcfglKOtSEUQ4ZI=";
      stripRoot = false;
    };
    x86_64-darwin = prev.fetchzip {
      url = "https://github.com/entireio/cli/releases/download/v${entireVersion}/entire_darwin_amd64.tar.gz";
      hash = "sha256-xQq0Vlhz9K8wRJ/g21YyCR/53XPXzJohV0dgY0GxTIk=";
      stripRoot = false;
    };
    x86_64-linux = prev.fetchzip {
      url = "https://github.com/entireio/cli/releases/download/v${entireVersion}/entire_linux_amd64.tar.gz";
      hash = "sha256-H3O4gurmCD5s52npSNSQpKcO4lBB8Afq4GB2BZmcv0g=";
      stripRoot = false;
    };
    aarch64-linux = prev.fetchzip {
      url = "https://github.com/entireio/cli/releases/download/v${entireVersion}/entire_linux_arm64.tar.gz";
      hash = "sha256-hdKVmaZHlDPxfNkAOhgS95nRZHP+Ypxb/HCfbBm8UbU=";
      stripRoot = false;
    };
  };

  src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");
in {
  entire = prev.stdenv.mkDerivation {
    pname = "entire";
    version = entireVersion;

    inherit src;

    dontUnpack = true;
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    installPhase = ''
      install -Dm755 $src/entire $out/bin/entire
      install -Dm644 $src/completions/entire.bash $out/share/bash-completion/completions/entire
      install -Dm644 $src/completions/entire.fish $out/share/fish/vendor_completions.d/entire.fish
      install -Dm644 $src/completions/entire.zsh $out/share/zsh/site-functions/_entire
    '';

    meta = with prev.lib; {
      description = "CLI tool that captures AI agent sessions alongside git commits";
      homepage = "https://github.com/entireio/cli";
      license = licenses.unfree;
      mainProgram = "entire";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
