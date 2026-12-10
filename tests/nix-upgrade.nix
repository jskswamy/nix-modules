# Known-good fixtures from this repo's own pkgs/*.nix, asserted by
# tests/check.sh. Needs --impure, same as tests/integration.nix, for
# getFlake on the working tree.
let
  introspect = import ../pkgs/nix-upgrade/introspect.nix {
    flakePath = toString ../.;
    system = builtins.currentSystem;
  };
  byName = name: builtins.head (builtins.filter (e: e.name == name) introspect);
  hunk = byName "hunk";
  leaf = byName "leaf";
  leafReader = byName "leaf-reader";
  beads = byName "beads";
  opencode = byName "opencode";
  moshiHook = byName "moshi-hook";
in {
  "hunk owner" = hunk.owner == "modem-dev";
  "hunk repo" = hunk.repo == "hunk";
  "hunk version present" = hunk.version != null;
  "leaf owner" = leaf.owner == "RivoLink";
  "leaf repo" = leaf.repo == "leaf";
  "leaf version present" = leaf.version == "1.29.3";
  "leaf-reader owner" = leafReader.owner == "DeepanshuMishraa";
  "leaf-reader repo" = leafReader.repo == "leaf";
  "leaf-reader version present" = leafReader.version == "0.21.1";
  "beads owner" = beads.owner == "gastownhall";
  "beads repo" = beads.repo == "beads";
  "opencode owner" = opencode.owner == "anomalyco";
  "opencode repo" = opencode.repo == "opencode";
  "moshi-hook owner is null" = moshiHook.owner == null;
  "moshi-hook repo is null" = moshiHook.repo == null;
}
