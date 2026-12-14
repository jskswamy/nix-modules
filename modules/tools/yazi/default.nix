{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) mkSource mkToolEnable;
  src = mkSource config ./config "modules/tools/yazi/config";
  fishSrc = mkSource config ./fish "modules/tools/yazi/fish";
  cfg = config.tools.yazi;
in {
  imports = [
    ../../_common
    ../../theme
  ];

  options.tools.yazi = {
    enable = mkToolEnable lib "yazi";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pkgs.yazi;
      description = ''
        Package providing yazi, installed when this tool is enabled.

        Set to null to configure yazi without installing it — for a
        binary that comes from the system, Homebrew, or cargo instead.
      '';
    };

    previewPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [
        pkgs.poppler_utils
        pkgs._7zz
        pkgs.jq
      ];
      description = ''
        Helper packages installed alongside yazi for PDF, archive, and JSON
        previews. Ignored when `package` is null.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home = {
      packages = lib.optionals (cfg.package != null) ([cfg.package] ++ cfg.previewPackages);
      file = {
        ".config/yazi/yazi.toml".source = src.file "yazi.toml";
        ".config/yazi/keymap.toml".source = src.file "keymap.toml";
        ".config/fish/functions/y.fish".source = fishSrc.file "functions/y.fish";
        ".config/fish/conf.d/yazi.fish".source = fishSrc.file "conf.d/yazi.fish";
      };
    };
  };
}
