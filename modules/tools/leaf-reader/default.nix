{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) ownPkg;
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  cfg = config.tools.leaf-reader;
  tomlFormat = pkgs.formats.toml {};

  leafBin =
    if cfg.package != null
    then lib.getExe cfg.package
    else "${config.home.homeDirectory}/.local/bin/leaf";

  rexPluginLua =
    if cfg.package != null
    then "${cfg.package}/share/leaf/rex/init.lua"
    else null;
in {
  imports = [
    ../../_common
  ];

  options.tools.leaf-reader = {
    enable = lib.mkEnableOption "leaf-reader (DeepanshuMishraa/leaf)";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = ownPkg pkgs "leaf-reader";
      description = ''
        Package providing leaf (DeepanshuMishraa/leaf), installed when this
        tool is enabled.

        Set to null to configure leaf-reader without installing it — for a
        binary that comes from the system, Homebrew, or cargo instead.
      '';
    };

    settings = lib.mkOption {
      type = tomlFormat.type;
      default = {};
      description = ''
        Optional settings written to `~/.config/leaf/config.toml`.
        Leave empty to keep `~/.config/leaf/config.toml` unmanaged.
      '';
    };

    rex = {
      enable = lib.mkEnableOption ''
        Leaf's Rex command palette plugin (`~/.config/rex/plugins/leaf/init.lua`),
        loaded from `~/.config/rex/terminal.lua`
      '';

      links = lib.mkEnableOption ''
        macOS Leaf Links default Markdown handler (`leaf rex links on`) so
        Cmd+Clicking Markdown paths in Rex opens them in a Leaf pane
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(config.tools.leaf.enable or false);
        message = "tools.leaf-reader and tools.leaf both provide bin/leaf and ~/.config/leaf/config.toml; disable tools.leaf when enabling tools.leaf-reader.";
      }
      {
        assertion = !(cfg.rex.enable && rexPluginLua == null);
        message = "tools.leaf-reader.rex.enable requires tools.leaf-reader.package to be non-null so the bundled Rex Lua plugin can be installed.";
      }
    ];

    home = {
      packages = lib.optional (cfg.package != null) cfg.package;

      file = lib.mkMerge [
        (lib.mkIf (cfg.settings != {}) {
          ".config/leaf/config.toml".source = tomlFormat.generate "leaf-reader-config.toml" cfg.settings;
        })
        (lib.mkIf (cfg.rex.enable && rexPluginLua != null) {
          ".config/rex/plugins/leaf/init.lua".source = rexPluginLua;
          ".config/rex/terminal.lua".text = lib.mkAfter ''
            -- leaf-reader: Rex command palette integration.
            dofile(os.getenv("HOME") .. "/.config/rex/plugins/leaf/init.lua").setup({
              bin = { ${builtins.toJSON leafBin} },
              path = (os.getenv("HOME") or "") .. "/.nix-profile/bin:" .. (os.getenv("HOME") or "") .. "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
            })
          '';
        })
      ];

      activation.leafRexLinks = lib.mkIf (isDarwin && cfg.rex.links) (
        lib.hm.dag.entryAfter ["writeBoundary" "linkGeneration" "installPackages"] ''
          if [[ ! -v DRY_RUN ]] && [[ -x ${lib.escapeShellArg leafBin} ]]; then
            ${lib.escapeShellArg leafBin} rex links on >/dev/null 2>&1 || true
          fi
        ''
      );
    };
  };
}
