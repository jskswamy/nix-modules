{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) mkToolEnable;
  cfg = config.tools.devenv;
in {
  imports = [
    ../../_common
    ../../theme
  ];

  options.tools.devenv = {
    enable = mkToolEnable lib "devenv";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pkgs.devenv;
      description = ''
        Package providing devenv, installed when this tool is enabled.

        Set to null to configure devenv without installing it — for a
        binary that comes from the system, Homebrew, or a language
        package manager instead.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.optional (cfg.package != null) cfg.package;
  };
}
