# Provide antigravity-cli (Google's Go-based TUI agent client) from Google's
# official pre-built binaries instead of nixpkgs, which lags upstream's
# release cadence.
_final: prev: let
  version = "1.6.2";
  buildId = "6330288968695808";
  wholeVersion = "${version}-${buildId}";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-KcN9LigJ7qDulvrrV3Pj+/WuUrRK9m82/HiNFFBv4e89ySGaFa/V9y/FT59+f8KDXySyPALw9cIIZkwfKKzTAA==";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-u21j/1GGFaraj8IktU+1si2RbjEcM/MBrrKlQpW3UQ/sjwitYdxDKiLFQGLH5G9QrQooBbCIJECKeiigYJfkiw==";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-OqSeEl4zzD0QrhU07cRNAgOMoRb+ubzpfzuD0eTlgJv6t9XldwxiWvGvd9VXGtzDmeYSHEtygXrask4n6/fa4g==";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${wholeVersion}/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-4RENsl890q2hXe2+idDNf8t2BtWAALAsYWZpkwcsSFOCVkugWdL0iKzvlNJziEDBwfmMv2rf3i6+CJC7ehf8hA==";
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
