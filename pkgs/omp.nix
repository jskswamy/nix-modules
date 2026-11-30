# Provide omp (oh-my-pi coding agent) from upstream GitHub release
# binaries instead of the flake's bun/crane source build. Consumers keep
# inputs.omp.homeManagerModules.default and set programs.omp.package to
# this overlay package so the module's config activation stays, without
# pulling the ~700 bun-pkg derivations into the system closure.
_final: prev: let
  version = "19.3.0";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-darwin-arm64";
      hash = "sha256-QnLr+1AZiZnF3ON4n0MdaA175Tyngqvj0I2o4YY2bYM=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-darwin-x64";
      hash = "sha256-jWJQLu3ox6QzEXmENNCjGhwCSjq8Vr7cTaIAzM+U/qE=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-linux-x64";
      hash = "sha256-QmwIEhI30wCRKuhjWbw9XFb+tS4LiyFZ1+x4JGj67ZY=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-linux-arm64";
      hash = "sha256-TNSKAlpVZz6pPZ0EFpfu1S2IBYIqhWtQuOfQJh7Yp6U=";
    };
  };
in {
  omp = prev.stdenvNoCC.mkDerivation {
    pname = "omp";
    inherit version;

    src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");

    dontUnpack = true;
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    nativeBuildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isElf [
      prev.autoPatchelfHook
    ];

    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/omp
      runHook postInstall
    '';

    meta = with prev.lib; {
      description = "OMP coding agent (oh-my-pi)";
      homepage = "https://github.com/can1357/oh-my-pi";
      license = licenses.mit;
      mainProgram = "omp";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
