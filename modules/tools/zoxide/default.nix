{
  config,
  lib,
  ...
}: let
  inherit (import ../../../lib) mkToolEnable;
  cfg = config.tools.zoxide;
in {
  imports = [
    ../../_common
    ../../theme
  ];

  options.tools.zoxide = {
    enable = mkToolEnable lib "zoxide";

    enableJumpAliases = lib.mkOption {
      type = lib.types.bool;
      default = !(config.tools.jump.enable or false);
      description = ''
        Register `j` and `ji` shell aliases for `z` and `zi`.

        Defaults to `true` unless `tools.jump.enable` is `true`, so enabling
        `jump` does not conflict on `j`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    programs.zoxide = {
      enable = lib.mkDefault true;
      enableFishIntegration = lib.mkDefault true;
    };

    home.shellAliases = lib.mkIf cfg.enableJumpAliases {
      j = "z";
      ji = "zi";
    };
  };
}
