{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) mkToolEnable ownPkg;
  cfg = config.tools.gwscli;
in {
  imports = [
    ../../_common
    ../../theme
  ];

  options.tools.gwscli = {
    enable = mkToolEnable lib "gwscli";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = ownPkg pkgs "gwscli";
      description = ''
        Package providing gwscli, installed when this tool is enabled.

        Set to null to configure gwscli without installing it — for a
        binary that comes from the system, Homebrew, or a language
        package manager instead.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.optional (cfg.package != null) cfg.package;
  };
}
