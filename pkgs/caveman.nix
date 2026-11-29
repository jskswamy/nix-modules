# caveman - token-saving CLI for coding agents (compression proxy, learn, shrink)
# https://github.com/JuliusBrussee/caveman
# The npm tarball is a dependency-free Node bundle.
# shortcut: the Go engine/proxy binaries are not packaged; the CLI fetches
# its own signature-checked copies into ~/.caveman/bin on first use. Package
# them from the bin-v* release if an offline or pinned install is needed.
_: prev: {
  caveman = prev.stdenv.mkDerivation rec {
    pname = "caveman";
    version = "4.2.0";

    src = prev.fetchurl {
      url = "https://registry.npmjs.org/@caveman-ai/cli/-/cli-${version}.tgz";
      hash = "sha256-AQk49fKzaTYOJIqr1iCJ6aiUqI0AWs4pskqC2pu8xMw=";
    };

    nativeBuildInputs = [prev.makeWrapper];

    installPhase = ''
      mkdir -p $out/lib/caveman $out/bin
      cp -r dist package.json $out/lib/caveman/
      makeWrapper ${prev.nodejs_24}/bin/node $out/bin/caveman \
        --add-flags "$out/lib/caveman/dist/index.js"
    '';

    meta = with prev.lib; {
      description = "Make coding agents say less and read less";
      homepage = "https://github.com/JuliusBrussee/caveman";
      license = licenses.asl20;
      mainProgram = "caveman";
    };
  };
}
