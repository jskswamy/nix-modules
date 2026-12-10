{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) ownPkg;
  cfg = config.tools.leaf-reader;
  tomlFormat = pkgs.formats.toml {};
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
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(config.tools.leaf.enable or false);
        message = "tools.leaf-reader and tools.leaf both provide bin/leaf and ~/.config/leaf/config.toml; disable tools.leaf when enabling tools.leaf-reader.";
      }
    ];

    home = {
      packages = lib.optional (cfg.package != null) cfg.package;
      file = lib.mkIf (cfg.settings != {}) {
        ".config/leaf/config.toml".source = tomlFormat.generate "leaf-reader-config.toml" cfg.settings;
      };
    };
  };
}
