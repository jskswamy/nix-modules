# Provide omp (oh-my-pi coding agent) from upstream GitHub release
# binaries instead of the flake's bun/crane source build. Consumers keep
# inputs.omp.homeManagerModules.default and set programs.omp.package to
# this overlay package so the module's config activation stays, without
# pulling the ~700 bun-pkg derivations into the system closure.
_final: prev: let
  version = "19.7.0";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-darwin-arm64";
      hash = "sha256-85IUfvg23hmCN12Ds0Sb85T8re8PW4ScAI5mDheupqs=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-darwin-x64";
      hash = "sha256-jWJQLu3ox6QzEXmENNCjGhwCSjq8Vr7cTaIAzM+U/qE=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-linux-x64";
      hash = "sha256-EFmJWDIR3dsTqcVsDmcfOA4z8Vq39+SgQlDn6qRBohY=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-linux-arm64";
      hash = "sha256-APMF5MHyM/+WiT7Qwkg6AMqitzJ32gh+PWKExMk3JDU=";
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
