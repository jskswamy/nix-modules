# Provide moshi-hook (daemon + CLI bridging AI coding agents to the Moshi
# mobile app, getmoshi.app) from upstream's own prebuilt binaries. Not in
# nixpkgs; the only other source is a Homebrew tap (rjyo/homebrew-moshi)
# whose install goes through Homebrew's Xcode-version preflight check,
# which is broken on pre-release macOS (Homebrew/brew#21216) even though
# this formula only unpacks a prebuilt binary and never compiles anything.
# Fetching the same binary directly via Nix skips that check entirely.
_final: prev: let
  moshiHookVersion = "0.4.87";

  sources = {
    aarch64-darwin = prev.fetchurl {
      url = "https://cdn.getmoshi.app/hook/v${moshiHookVersion}/moshi-hook-app_Darwin_arm64.tar.gz";
      hash = "sha256-x8C0xdAVkIEZnAC5S+9zv0k7YrxIqaNL561fRv30J0A=";
    };
    x86_64-darwin = prev.fetchurl {
      url = "https://cdn.getmoshi.app/hook/v${moshiHookVersion}/moshi-hook-app_Darwin_x86_64.tar.gz";
      hash = "sha256-inyruEj0nc0vYq/FYN6UPtLSFTgFsNgIQ13ZInxifhQ=";
    };
    aarch64-linux = prev.fetchurl {
      url = "https://cdn.getmoshi.app/hook/v${moshiHookVersion}/moshi-hook_Linux_arm64.tar.gz";
      hash = "sha256-rZWs8+VFM4QNQJSnaxlJ9lQED68V8mGa+9a0Am+6K5I=";
    };
    x86_64-linux = prev.fetchurl {
      url = "https://cdn.getmoshi.app/hook/v${moshiHookVersion}/moshi-hook_Linux_x86_64.tar.gz";
      hash = "sha256-vl2cVBCtHL32GaymJDveIr78JTxtPJ2APmCiog22fBo=";
    };
  };

  src = sources.${prev.stdenv.hostPlatform.system} or (throw "Unsupported system: ${prev.stdenv.hostPlatform.system}");
in {
  moshi-hook = prev.stdenv.mkDerivation {
    pname = "moshi-hook";
    version = moshiHookVersion;

    inherit src;

    sourceRoot = ".";
    # Skip fixup on Darwin: patching a downloaded, already-signed binary
    # (strip/install_name_tool) invalidates its signature and Gatekeeper
    # kills it on launch.
    dontFixup = prev.stdenv.hostPlatform.isDarwin;

    installPhase =
      if prev.stdenv.hostPlatform.isDarwin
      then ''
        mkdir -p $out/libexec $out/bin
        cp -R MoshiHook.app $out/libexec/MoshiHook.app
        ln -s $out/libexec/MoshiHook.app/Contents/MacOS/moshi-hook $out/bin/moshi-hook
        ln -s moshi-hook $out/bin/moshi
        if [ -f $out/libexec/MoshiHook.app/Contents/MacOS/mata ]; then
          ln -s $out/libexec/MoshiHook.app/Contents/MacOS/mata $out/bin/mata
        fi
        if [ -f $out/libexec/MoshiHook.app/Contents/MacOS/moshi-tunnel ]; then
          ln -s $out/libexec/MoshiHook.app/Contents/MacOS/moshi-tunnel $out/bin/moshi-tunnel
        fi
      ''
      else ''
        install -Dm755 moshi-hook $out/bin/moshi-hook
        ln -s moshi-hook $out/bin/moshi
        if [ -f moshi-tunnel ]; then
          install -Dm755 moshi-tunnel $out/bin/moshi-tunnel
        fi
      '';

    meta = with prev.lib; {
      description = "Portable daemon + CLI that bridges AI coding agents to the Moshi mobile app";
      homepage = "https://getmoshi.app";
      mainProgram = "moshi-hook";
      platforms = ["aarch64-darwin" "x86_64-darwin" "x86_64-linux" "aarch64-linux"];
    };
  };
}
