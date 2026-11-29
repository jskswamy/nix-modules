# Caveman CLI and always-on voice. Its skills and plugin come through
# tools.skillshare; this installs the CLI, keeps its usage telemetry off and
# turns the voice on in harnesses the plugin cannot start itself.
#
# `caveman setup` is left to the user: it rewrites agent settings (for
# Claude Code, ANTHROPIC_BASE_URL in settings.json) to route through the
# local proxy.
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) mkToolEnable ownPkg;
  cfg = config.tools.caveman;

  # Caveman's own always-on rule, the text its installer writes for hosts
  # without a session hook. Pinned to the commit the skillshare fixture uses.
  rule = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/JuliusBrussee/caveman/e74a11ccdb38b98d15c9f9545787c907dd15f0ab/src/rules/caveman-activate.md";
    hash = "sha256-75loE0btL/GTLhJk+1zfG1u4ulTWL38gXuu9mXOXmAI=";
  };

  # Claude's plugin starts caveman from its SessionStart hook. Codex's plugin
  # carries skills only, and Pi and OpenCode get standalone skills, so each
  # of their profiles reads the rule from its global AGENTS.md instead.
  ruleAgents = ["codex" "opencode" "pi"];
  ruleFiles =
    lib.optionals (config.tools.skillshare.enable or false)
    (lib.mapAttrsToList (_: p: "${p.configDir}/AGENTS.md")
      (lib.filterAttrs (_: p: builtins.elem p.agent ruleAgents) config.tools.skillshare.profiles));
in {
  options.tools.caveman = {
    enable = mkToolEnable lib "caveman";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = ownPkg pkgs "caveman";
      description = ''
        Package providing the caveman CLI, installed when this tool is enabled.

        Set to null to keep only the telemetry setting, for a CLI installed
        some other way (npm, bun).
      '';
    };

    alwaysOn = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Start every Codex, OpenCode and Pi profile in caveman mode by keeping
        caveman's always-on rule in a marked block of the profile's global
        AGENTS.md. Text outside the block is left alone; turning this off
        removes the block. Claude profiles follow caveman's own defaultMode
        in ~/.config/caveman/config.json instead.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.optional (cfg.package != null) cfg.package;
    # The CLI persists this env opt-out into its own config on the next
    # interactive run, so agent hooks launched outside a shell honour it too.
    home.sessionVariables.CAVEMAN_TELEMETRY = "0";

    home.activation.cavemanRules = lib.hm.dag.entryAfter ["writeBoundary"] ''
      for f in ${lib.escapeShellArgs ruleFiles}; do
        # A symlinked AGENTS.md belongs to something else.
        if [ -L "$f" ]; then continue; fi
        ${lib.optionalString (!cfg.alwaysOn) ''if [ ! -e "$f" ]; then continue; fi''}
        tmp="$(mktemp)"
        if [ -e "$f" ]; then
          ${pkgs.gawk}/bin/awk '/^<!-- caveman-begin -->$/{s=1} !s{print} /^<!-- caveman-end -->$/{s=0}' "$f" > "$tmp"
        fi
        ${lib.optionalString cfg.alwaysOn ''
        { echo '<!-- caveman-begin -->'; cat ${rule}; echo '<!-- caveman-end -->'; } >> "$tmp"
      ''}
        if cmp -s "$tmp" "$f"; then
          rm -f "$tmp"
        elif [ ! -s "$tmp" ]; then
          # Only the block was there: nothing of the user's is lost.
          rm -f "$tmp"
          $DRY_RUN_CMD rm -f "$f"
        else
          $DRY_RUN_CMD mkdir -p "$(dirname "$f")"
          $DRY_RUN_CMD mv "$tmp" "$f"
        fi
      done
    '';
  };
}
