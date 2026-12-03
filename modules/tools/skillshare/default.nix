# Skillshare: manages skills, plugin bundles, MCP and hooks across agents.
#
# Skillshare writes resolved versions, digests and bindings back into its
# config.yaml, so that file stays mutable and is never linked from the
# store. Activation only adds what is missing through the CLI (see
# reconcile.sh) and syncs; upstream updates are opt-in.
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (import ../../../lib) mkToolEnable ownPkg;
  inherit (lib) mkOption types;
  cfg = config.tools.skillshare;
  home = config.home.homeDirectory;

  entry = types.submodule {
    options = {
      name = mkOption {
        type = types.str;
        description = "Name Skillshare lists the entry under once added; its presence skips the add.";
      };
      args = mkOption {
        type = types.listOf types.str;
        description = "Noninteractive Skillshare CLI arguments that add the entry.";
      };
      options = mkOption {
        type = types.attrsOf (types.attrsOf types.anything);
        default = {};
        description = "MCP only: per-client `options` written into the entry once added.";
      };
    };
  };
  entries = kind:
    mkOption {
      type = types.listOf entry;
      default = [];
      description = "${kind} to add when missing.";
    };

  profile = types.submodule {
    options = {
      agent = mkOption {
        type = types.str;
        description = "Skillshare agent this profile is an account of.";
      };
      configDir = mkOption {
        type = types.str;
        description = "The agent's config directory for this profile.";
      };
    };
  };

  # A profile named after its agent is that agent's built-in target, which
  # takes a skills path; any other is an account target, whose MCP, hook
  # and plugin state Skillshare writes under its own config directory.
  target = name: p:
    if name == p.agent
    then {
      inherit name;
      args = ["target" "add" name "${p.configDir}/skills"];
      dirs = ["${p.configDir}/skills"];
    }
    else {
      inherit name;
      args = ["target" "add" name "--agent" p.agent "--config-dir" p.configDir];
      dirs = [p.configDir];
    };

  declarations = {
    inherit (cfg) updateOnActivation;
    targets = lib.mapAttrsToList target cfg.profiles;
    # Plugin sync drives each agent's own CLI.
    agents = lib.unique (lib.mapAttrsToList (_: p: p.agent) cfg.profiles);
    # OpenCode V2 will not load the file URL Skillshare writes. Reconcile
    # adds the plugin directory beside it in each of these configs.
    opencodeConfigDirs = lib.mapAttrsToList (_: p: p.configDir) (lib.filterAttrs (_: p: p.agent == "opencode") cfg.profiles);
    inherit (cfg.resources) excludes skills plugins mcp hooks;
  };

  # Approved resource policy.
  #
  # Which agents can take each complete bundle comes from Skillshare's own
  # plugin discovery, recorded in fixtures/plugins.json. A bundle is bound
  # to every compatible target. Standalone skills cover compatibility gaps
  # only; targets with the native bundle exclude those fallback copies.
  compat = (lib.importJSON ./fixtures/plugins.json).plugins;
  jskswamyBundles = ["bivouac" "codebase" "commit-tools" "craft" "devenv" "gate" "jot" "refactor" "sketch-note" "study" "typst-notes"];
  # Skillshare package name -> source. Stable Superpowers is the default
  # branch of obra/superpowers; superpowers-dev is its `dev` ref. The
  # official marketplace lists Matt Pocock's skills as an external source,
  # which Skillshare takes only from its own repository.
  bundles =
    {
      ponytail = "DietrichGebert/ponytail";
      caveman = "JuliusBrussee/caveman";
      superpowers = "obra/superpowers";
      beads = "steveyegge/beads";
      egm = "google/elephant-goldfish-model";
      context7 = "anthropics/claude-plugins-official";
      gopls-lsp = "anthropics/claude-plugins-official";
      mattpocock-skills = "mattpocock/skills";
      # Pi-only extensions from the pi.dev gallery: multi-agent delegation,
      # executor/advisor flow, side conversations and security audits. Other
      # agents cannot load Pi packages, so the compat matrix binds these to
      # every Pi profile, Bivouac instances included.
      # pi-subagents imports npm packages at runtime (yaml, jiti, ...). A git
      # source is copied without `npm install`, so it is added from npm and
      # Pi installs its dependencies.
      pi-subagents = "npm:pi-subagents";
      pi-advisor-flow = "philipbrembeck/pi-advisor";
      pi-btw = "dbachelder/pi-btw";
      # Runs a Claude Code-style statusLine command in Pi's footer, so Pi
      # can share tools.oh-my-posh's claude.toml. Pinned: a young
      # single-maintainer package that runs inside every Pi session.
      pi-statusline = "npm:pi-statusline@0.0.2";
      vigolium-piolium = "vigolium/piolium";
    }
    // lib.genAttrs jskswamyBundles (_: "jskswamy/skills");

  profileNames = builtins.attrNames cfg.profiles;
  ofAgent = agents: builtins.filter (t: builtins.elem cfg.profiles.${t}.agent agents) profileNames;
  bundleTargets = name: ofAgent compat.${name}.agents;
  targetArgs = lib.concatMap (t: ["--target" t]);
  claudeTargets = ofAgent ["claude"];
  rexTargets = ofAgent ["claude" "codex"];
  rexEnabled = config.tools.rex.enable or false;
  # Same flag `rex skill setup` appends to its stub and hook when naming is off.
  rexNamingFlag = lib.optionalString (!(config.tools.rex.sessionNaming or false)) " --feature-session-naming=false";
  # Exact byte-for-byte stub expected by `rex skill status` (must not be
  # reformatted by markdownlint/prettier).
  rexSkill = pkgs.writeTextDir "rex/SKILL.md" ''
    ---
    name: rex
    description: Use the rex CLI to manage Rex sessions, open tabs, arrange panes, run commands, inspect terminal output, and control connected Rex apps.
    metadata:
      rex-stub: "2"
    ---
    <!-- Installed by "rex skill setup". Remove it with "rex skill remove". -->

    Run `rex __internal skill${rexNamingFlag}` and follow the guide it prints. The guide comes from
    the installed Rex CLI, so it describes the commands available in that version.

    If the command fails, the installed Rex version predates the guide. Start with
    `rex whoami --json`, then use `rex --help` and `rex COMMAND --help`.
  '';

  plugins =
    lib.mapAttrsToList (name: source: {
      inherit name;
      # An npm source names its package and takes no --plugin.
      args =
        ["plugin" "add" source]
        ++ lib.optionals (!lib.hasPrefix "npm:" source) ["--plugin" name]
        ++ targetArgs (bundleTargets name)
        ++ ["--json"];
    })
    bundles;

  excludes = lib.filterAttrs (_: v: v != []) (lib.genAttrs profileNames (t:
    lib.concatMap (name: compat.${name}.skills or [])
    (builtins.filter (name:
      !(builtins.elem name jskswamyBundles)
      && bundleTargets name != profileNames
      && builtins.elem t (bundleTargets name))
    (builtins.attrNames bundles))));

  skills =
    # Every target gets the jskswamy bundles natively; only release is standalone.
    [
      {
        name = "release";
        args = ["install" "jskswamy/skills/skills/release" "-y"];
      }
    ]
    ++ lib.optional (bundleTargets "beads" != profileNames) {
      name = "beads";
      args = ["install" "steveyegge/beads/plugins/beads/skills/beads" "-y"];
    }
    ++ lib.optional (bundleTargets "egm" != profileNames) {
      name = "egm_review";
      args = ["install" "google/elephant-goldfish-model/skills" "--kind" "skill" "--all" "-y"];
    }
    # The repository holds more skills than its bundle; select exactly the
    # bundle's (`--skill` is noninteractive and refuses `-y`).
    ++ lib.optional (bundleTargets "mattpocock-skills" != profileNames) {
      name = "setup-matt-pocock-skills";
      args = ["install" "mattpocock/skills" "--skill" (lib.concatStringsSep "," compat.mattpocock-skills.skills)];
    }
    # Ponytail and Superpowers publish no OpenCode package. Their skills
    # reach OpenCode as standalone copies; targets that have the native
    # bundle exclude them, so they are not installed twice.
    ++ lib.optional (bundleTargets "ponytail" != profileNames) {
      name = "ponytail";
      args = ["install" "DietrichGebert/ponytail/skills" "--skill" (lib.concatStringsSep "," compat.ponytail.skills)];
    }
    # Caveman's plugin binds no Pi or OpenCode target either.
    ++ lib.optional (bundleTargets "caveman" != profileNames) {
      name = "caveman";
      args = ["install" "JuliusBrussee/caveman/skills" "--skill" (lib.concatStringsSep "," compat.caveman.skills)];
    }
    ++ lib.optional (bundleTargets "superpowers" != profileNames) {
      name = "using-superpowers";
      args = ["install" "obra/superpowers/skills" "--skill" (lib.concatStringsSep "," compat.superpowers.skills)];
    }
    ++ lib.optional rexEnabled {
      name = "rex";
      args = ["install" "${rexSkill}/rex" "-y"];
    };

  mcpAdd = name: targets: rest: {
    inherit name;
    args = ["mcp" "add" name] ++ targetArgs targets ++ rest;
  };
  mcp = lib.mapAttrsToList (name: s: mcpAdd name s.profiles s.args // {inherit (s) options;}) cfg.mcpServers;
  unknownMcpProfiles = lib.concatLists (lib.mapAttrsToList (name: s:
    map (p: "${name} -> ${p}") (builtins.filter (p: !(cfg.profiles ? ${p})) s.profiles))
  cfg.mcpServers);

  mcpServer = types.submodule {
    options = {
      profiles = mkOption {
        type = types.listOf types.str;
        default = profileNames;
        defaultText = lib.literalMD "every profile in `tools.skillshare.profiles`";
        description = "Profiles (target names) the server is added to.";
      };
      args = mkOption {
        type = types.listOf types.str;
        description = ''
          `skillshare mcp add` arguments after the target flags:
          `["--url" URL]` for an HTTP server, `["--" COMMAND ARGS...]` for stdio.
        '';
      };
      options = mkOption {
        type = types.attrsOf (types.attrsOf types.anything);
        default = {};
        example = {
          claude.oauth = {
            clientId = "123.apps.googleusercontent.com";
            callbackPort = 8765;
          };
        };
        description = ''
          Skillshare `options`: native per-server fields keyed by client,
          which `skillshare mcp add` has no flag for (Claude's `oauth`, a
          Codex timeout). Written into the new entry right after it is
          added. Credentials must be environment references, never literals.
        '';
      };
    };
  };

  # Defaults at mkDefault per field, so a consumer adds names alongside
  # them, or overrides one field, without restating the rest.
  defaults = lib.mapAttrs (_: lib.mapAttrs (_: lib.mkDefault));

  # RTK contributes its command-rewrite hook only. Pi is left out: its
  # Skillshare hooks take code, not events, and `rtk hook` has no pi mode.
  rtkHook = builtins.toFile "skillshare-rtk-hook.json" (builtins.toJSON {
    bindings = lib.genAttrs claudeTargets (_: {
      events.PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "rtk hook claude";
            }
          ];
        }
      ];
    });
  });
  rexHook = builtins.toFile "skillshare-rex-hook.json" (builtins.toJSON {
    bindings = lib.genAttrs rexTargets (t: {
      events.SessionStart = [
        {
          hooks = [
            {
              type = "command";
              command = "/bin/sh -c 'rex __internal session-start --agent ${cfg.profiles.${t}.agent}${rexNamingFlag} 2>/dev/null || true'";
              timeout = 5;
            }
          ];
        }
      ];
    });
  });
  hooks =
    lib.optional (claudeTargets != []) {
      name = "rtk";
      args = ["hooks" "add" "rtk" "--file" rtkHook];
    }
    ++ lib.optional (rexEnabled && rexTargets != []) {
      name = "rex";
      args = ["hooks" "add" "rex" "--file" rexHook];
    };

  skillshare =
    if cfg.package != null
    then lib.getExe cfg.package
    else "skillshare";

  # One reconcile invocation for activation and the on-demand updater.
  reconcile = ''
    XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome} \
    PYTHON=${pkgs.python3}/bin/python3 \
    PATH=${lib.makeBinPath [pkgs.jq pkgs.yq-go pkgs.coreutils pkgs.gnugrep]}:${config.home.profileDirectory}/bin:$PATH \
      ${pkgs.bash}/bin/bash ${./.}/reconcile.sh ${lib.escapeShellArg skillshare} ${pkgs.writeText "skillshare-declarations.json" (builtins.toJSON declarations)}'';

  # Upstream updates need the network and take minutes, so they run on
  # demand rather than on every activation unless updateOnActivation is set.
  updater = pkgs.writeShellScriptBin "skillshare-update" ''
    # Update every managed plugin and standalone skill, then sync them to
    # each agent, after adding anything declared but missing.
    ${reconcile} --update "$@"
  '';
in {
  options.tools.skillshare = {
    declarations = mkOption {
      internal = true;
      readOnly = true;
      default = declarations;
      description = "Everything activation hands reconcile.sh.";
    };

    enable = mkToolEnable lib "skillshare";

    package = mkOption {
      type = types.nullOr types.package;
      default = ownPkg pkgs "skillshare";
      description = ''
        Package providing skillshare, installed when this tool is enabled.

        Set to null to reconcile with a skillshare found on PATH instead.
      '';
    };

    syncOnActivation = mkOption {
      type = types.bool;
      default = true;
      description = "Run `sync --all` and `sync plugins` after reconciling on activation.";
    };

    updateOnActivation = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Update all managed plugins and standalone skills before syncing on
        activation, preserving normal audit and local-edit protections.
        Independent of syncOnActivation; plugin updates can modify native
        installations. Requires network access and can slow activation.
        Failures warn without aborting activation. Dry runs never update.
        Leave it off to update on demand with the installed
        `skillshare-update` command instead.
      '';
    };

    profiles = mkOption {
      type = types.attrsOf profile;
      example = lib.literalExpression ''
        {
          claude-extra = {
            agent = "claude";
            configDir = "''${config.home.homeDirectory}/.claude-extra";
          };
        }
      '';
      description = ''
        Agent profiles Skillshare targets, keyed by target name.

        Defaults to `claude` (~/.claude) and `pi` (~/.pi/agent), plus
        `antigravity-cli` (~/.gemini/antigravity-cli), `codex` (~/.codex)
        and `opencode` (~/.config/opencode) when those tools are enabled. Names you
        define are added alongside them. A name equal to its `agent` is that
        agent's built-in target (skills under `configDir/skills`); any other
        name is an account target, added with
        `--agent AGENT --config-dir CONFIGDIR`. Use `lib.mkForce` on the
        whole set to drop the defaults.
      '';
    };

    mcpServers = mkOption {
      type = types.attrsOf mcpServer;
      example = lib.literalExpression ''
        {
          extra = {
            profiles = ["claude-extra"];
            args = ["--url" "https://mcp.example.com/mcp"];
          };
        }
      '';
      description = ''
        MCP servers to add, keyed by name, each to the profiles it lists.

        Defaults to `chrome-devtools`, `superlogical`, `time` unless
        `timeServerPackage` is null, `codebase-memory-mcp` unless
        `codebaseMemoryPackage` is null, and, with `enableAgentgateway`,
        `agentgateway`, each on every profile. Names you define are added
        alongside them. Context7 comes with its plugin bundle, not from here.

        An entry is added only while Skillshare does not list its name;
        activation never refreshes it afterwards. Changing `args` or
        `profiles` of an existing server (a new Chrome DevTools pin, the
        gateway port, another time package) needs `skillshare mcp remove
        NAME` first.
      '';
    };

    timeServerPackage = mkOption {
      type = types.nullOr types.package;
      default = pkgs.mcp-server-time.overridePythonAttrs (_: {
        dontCheckRuntimeDeps = true;
        doCheck = false;
      });
      defaultText = lib.literalExpression "pkgs.mcp-server-time";
      description = ''
        Package installed for the `time` MCP server. It is registered by its
        stable profile path, `home.profileDirectory/bin/mcp-server-time`, so
        upgrades need no re-registration. Set to null to drop the `time`
        server; declare `mcpServers.time` yourself to register your own.
      '';
    };

    rtkPackage = mkOption {
      type = types.nullOr types.package;
      default = (import ../../../pkgs/rtk.nix pkgs pkgs).rtk;
      defaultText = lib.literalExpression "(import ../../../pkgs/rtk.nix pkgs pkgs).rtk";
      description = ''
        Package installed for the `rtk hook claude` command-rewrite hook that
        Skillshare binds to the Claude profiles. Without `rtk` on `PATH` every
        Bash tool call runs a hook that fails. Set to null if another module
        provides it.
      '';
    };

    codebaseMemoryPackage = mkOption {
      type = types.nullOr types.package;
      default = ownPkg pkgs "codebase-memory-mcp";
      defaultText = lib.literalExpression ''ownPkg pkgs "codebase-memory-mcp"'';
      description = ''
        Package installed for the `codebase-memory-mcp` MCP server, which the
        `codebase` plugin's skills and hooks lean on. It is registered by its
        stable profile path on every profile. Set to null to drop the server.
      '';
    };

    enableAgentgateway = mkOption {
      type = types.bool;
      # The AgentGateway daemon runs only as a Darwin launchd agent.
      default = pkgs.stdenv.hostPlatform.isDarwin;
      description = ''
        Whether to register the local AgentGateway MCP endpoint. Like every
        MCP entry it is set once; a later port change is not re-registered.
      '';
    };

    enableLocalMcp = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Whether to register the local 1mcp aggregator endpoint instead of
        registering the default stdio MCP servers (`chrome-devtools`, `time`,
        `codebase-memory-mcp`) directly on every profile. The `time` and
        `codebase-memory-mcp` packages remain installed so 1mcp can run them.
      '';
    };

    resources = {
      excludes = mkOption {
        type = types.attrsOf (types.listOf types.str);
        default = {};
        description = "Skill exclude patterns to add to each target when missing.";
      };
      skills = entries "Skill installs";
      plugins = entries "Plugins";
      mcp = entries "MCP servers";
      hooks = entries "Hook entries";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = lib.filter (p: p != null) [cfg.package cfg.timeServerPackage cfg.rtkPackage cfg.codebaseMemoryPackage updater];

    assertions = [
      {
        assertion = unknownMcpProfiles == [];
        message = "tools.skillshare.mcpServers lists unknown profiles: ${lib.concatStringsSep ", " unknownMcpProfiles}";
      }
    ];

    tools.skillshare = {
      profiles = defaults ({
          claude = {
            agent = "claude";
            configDir = "${home}/.claude";
          };
          pi = {
            agent = "pi";
            configDir = "${home}/.pi/agent";
          };
        }
        # Only when the CLI is installed; skillshare knows `agy` as this agent.
        // lib.optionalAttrs (config.tools.antigravity-cli.enable or false) {
          antigravity-cli = {
            agent = "antigravity-cli";
            configDir = "${home}/.gemini/antigravity-cli";
          };
        }
        // lib.optionalAttrs (config.tools.codex.enable or false) {
          codex = {
            agent = "codex";
            configDir = "${home}/.codex";
          };
        }
        // lib.optionalAttrs (config.tools.opencode.enable or false) {
          opencode = {
            agent = "opencode";
            configDir = "${home}/.config/opencode";
          };
        });

      mcpServers = defaults ({
          superlogical.args = ["--url" "https://www.superlogical.com/rex/community-mcp"];
        }
        // lib.optionalAttrs (!cfg.enableLocalMcp) ({
            chrome-devtools.args = ["--" "npx" "-y" "chrome-devtools-mcp@1.11.0" "--browser-url" "http://localhost:9222"];
          }
          // lib.optionalAttrs (cfg.timeServerPackage != null) {
            time.args = ["--" "${config.home.profileDirectory}/bin/mcp-server-time"];
          }
          // lib.optionalAttrs (cfg.codebaseMemoryPackage != null) {
            codebase-memory-mcp.args = ["--" "${config.home.profileDirectory}/bin/codebase-memory-mcp"];
          })
        // lib.optionalAttrs cfg.enableLocalMcp {
          "1mcp".args = ["--url" "http://127.0.0.1:${toString (config.tools.local-mcp.port or 3051)}/mcp"];
        }
        // lib.optionalAttrs cfg.enableAgentgateway {
          agentgateway.args = ["--url" "http://127.0.0.1:${toString (config.tools.agentgateway.port or 3050)}/mcp"];
        });

      resources = {inherit excludes skills plugins mcp hooks;};
    };

    # Failure warns instead of aborting the rest of activation; reconcile
    # still attempts every step before reporting it. The agent CLIs that
    # plugin installs drive come from the freshly installed profile.
    home.activation.skillshare = lib.hm.dag.entryAfter ["writeBoundary" "linkGeneration" "installPackages"] ''
      if [[ -v DRY_RUN ]]; then
        verboseEcho "Skipping skillshare reconcile in dry run"
      else
        ${reconcile} ${lib.optionalString (!cfg.syncOnActivation) "--no-sync"} ||
          warnEcho "skillshare reconcile reported failures; see the warnings above"
      fi
    '';
  };
}
