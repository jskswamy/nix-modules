# nixpkgs lags upstream ccusage; build a newer release with the nixpkgs
# recipe. Drop this overlay once nixpkgs catches up.
_final: prev: {
  # 20.1.x uses str::trim_prefix, stable only from Rust 1.100.
  ccusage =
    (prev.ccusage.override {
      inherit (prev.rustPackages_1_100) rustPlatform;
    }).overrideAttrs (finalAttrs: old: {
      version = "20.1.2";

      src = prev.fetchFromGitHub {
        owner = "ccusage";
        repo = "ccusage";
        tag = "v${finalAttrs.version}";
        hash = "sha256-a9R/y5KhceB33hDF1AMqi99tB3jpamQ4QqmAhaqAdU0=";
      };

      cargoDeps = prev.rustPackages_1_100.rustPlatform.fetchCargoVendor {
        inherit (finalAttrs) src cargoRoot;
        hash = "sha256-y+fmOGBsWVZRG3woMY5xa9PJgTSHDGzO8nwRVHaLxWg=";
      };

      # Pricing table pinned by the litellm input in upstream's flake.lock
      # for this release; keep it in sync when bumping the version.
      env =
        old.env
        // {
          CCUSAGE_PRICING_JSON_PATH = prev.fetchurl {
            url = "https://raw.githubusercontent.com/BerriAI/litellm/6627d4f61848a467a11931acda439426273bffc4/model_prices_and_context_window.json";
            hash = "sha256-nJVcU6ybLHlK/Vl7q1YK+KY6myOyEzQIPsUiAcBp9go=";
          };
        };
    });
}
