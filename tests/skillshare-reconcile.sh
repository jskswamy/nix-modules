#!/usr/bin/env bash
# Runs modules/tools/skillshare/reconcile.py against a fake skillshare that
# records its calls and answers list commands from a state directory, then
# asserts the reconcile contract: add missing entries, reconcile declared
# changes, always sync, warn (never delete undeclared entries) on failure.
# shellcheck disable=SC2016,SC2034,SC2329 # assertions are eval'd strings
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config"
export FAKE_LOG="$tmp/calls" FAKE_STATE="$tmp/state" FAKE_FAIL="$tmp/fail"
mkdir -p "$HOME" "$FAKE_STATE"
: >"$FAKE_FAIL"

fake="$tmp/skillshare"
cat >"$fake" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$FAKE_LOG"
names() { jq -R . "$FAKE_STATE/$1" 2>/dev/null | jq -s .; }
fail() { grep -qx "$1" "$FAKE_FAIL"; }
cfg="$XDG_CONFIG_HOME/skillshare/config.yaml"
# FAKE_EMPTY=null|nokey prints that instead of an empty listing.
if [[ $* == *" --json" && ${FAKE_EMPTY:-} && ! -s $FAKE_STATE/$(case $1 in list) echo skill ;; hooks) echo hook ;; *) echo "$1" ;; esac) ]]; then
	case $FAKE_EMPTY in null) echo null ;; nokey) echo '{}' ;; esac
	exit 0
fi
case "$*" in
"init "*) mkdir -p "${cfg%/*}" && echo "targets: {}" >"$cfg" ;;
"target list --json")
	names filter >"$FAKE_STATE/.filters.json"
	names target | jq --slurpfile f "$FAKE_STATE/.filters.json" \
		'{targets: map(. as $t | {name: ., exclude: [$f[0][] | select(startswith($t + ":")) | ltrimstr($t + ":")]})}'
	;;
"list --json") names skill | jq 'map({name: .})' ;;
"plugin list --json")
	touch "$FAKE_STATE/binding"
	names plugin | jq --rawfile bindings "$FAKE_STATE/binding" '
		map(. as $name | {key: ., value: {
			source: (env.FAKE_PLUGIN_SOURCE // ("org/" + $name)), plugin: $name,
			sourceRef: (env.FAKE_SOURCE_REF // ""),
			bindings: ($bindings | split("\n") | map(select(startswith($name + ":")) | ltrimstr($name + ":")
				| {key: ., value: {disabled: (. == env.FAKE_DISABLED_TARGET)}}) | from_entries)
		}}) | {packages: from_entries}'
	;;
"mcp check --no-dns --json") names mcp | jq '{servers: map({name: .})}' ;;
"hooks list --json")
	mkdir -p "$FAKE_STATE/hook-defs"
	names hook | jq --arg dir "$FAKE_STATE/hook-defs" 'map(. as $k | {key: $k, value: ($ENV[$k] // {})}) | {source: {entries: from_entries}}' |
		jq --slurpfile defs <(for f in "$FAKE_STATE/hook-defs"/*.json; do [[ -f $f ]] && jq -n --arg k "$(basename "$f" .json)" --slurpfile v "$f" '{($k): ($v[0] // {})}'; done | jq -s 'add // {}') \
			'.source.entries |= with_entries(.value = ($defs[0][.key] // {}))'
	;;
"target add "*) fail "$3" && exit 1; grep -qx "$3" "$FAKE_STATE/target" 2>/dev/null || echo "$3" >>"$FAKE_STATE/target" ;;
"target remove "*)
	fail "$3" && exit 1
	sed -i.bak "/^$3$/d" "$FAKE_STATE/target"
	;;
"target "*" --add-exclude "*)
	fail "$2" && exit 1
	t=$2
	shift 2
	while (($#)); do echo "$t:$2" >>"$FAKE_STATE/filter" && shift 2; done
	;;
"install "*)
	fail "$2" && exit 1
	skill_list=""
	prev=""
	for tok in "$@"; do
		[[ $prev == "--skill" ]] && skill_list=$tok
		prev=$tok
	done
	if [[ -n $skill_list ]]; then
		IFS=, read -ra sks <<<"$skill_list"
		for sk in "${sks[@]}"; do
			grep -qx "$sk" "$FAKE_STATE/skill" 2>/dev/null || echo "$sk" >>"$FAKE_STATE/skill"
		done
	else
		grep -qx "$(basename "$2")" "$FAKE_STATE/skill" 2>/dev/null || basename "$2" >>"$FAKE_STATE/skill"
	fi
	;;
"plugin add "*)
	fail "$3" && exit 1
	name=$(basename "$3") targets=()
	shift 3
	while (($#)); do
		case $1 in
		--plugin | --name) name=$2; shift 2 ;;
		--target) targets+=("$2"); shift 2 ;;
		--source-ref) shift 2 ;;
		*) shift ;;
		esac
	done
	for target in "${targets[@]}"; do fail "$name:$target" && exit 1; done
	grep -qx "$name" "$FAKE_STATE/plugin" 2>/dev/null || echo "$name" >>"$FAKE_STATE/plugin"
	for target in "${targets[@]}"; do echo "$name:$target" >>"$FAKE_STATE/binding"; done
	;;
"mcp add "* | "mcp edit "*)
	fail "$3" && exit 1
	grep -qx "$3" "$FAKE_STATE/mcp" 2>/dev/null || echo "$3" >>"$FAKE_STATE/mcp"
	;;
"hooks add "* | "hooks edit "*)
	fail "$3" && exit 1
	grep -qx "$3" "$FAKE_STATE/hook" 2>/dev/null || echo "$3" >>"$FAKE_STATE/hook"
	mkdir -p "$FAKE_STATE/hook-defs"
	[[ -s ${5:-} ]] && cp "$5" "$FAKE_STATE/hook-defs/$3.json"
	exit 0
	;;
"plugin update --all --global --json") fail pluginupdate && exit 1; exit 0 ;;
"update --all --global --json") fail skillupdate && exit 1; exit 0 ;;
"sync --all" | "sync plugins") fail sync && exit 1; exit 0 ;;
"hooks sync "*" --replace") fail hooksync && exit 1; exit 0 ;;
*) echo "fake skillshare: unexpected: $*" >&2; exit 99 ;;
esac
EOF
chmod +x "$fake"

decl="$tmp/decl.json"
cat >"$decl" <<EOF
{
  "targets": [
    {"name": "claude", "args": ["target", "add", "claude", "$HOME/.claude/skills"], "dirs": ["$HOME/.claude/skills"]},
    {"name": "claude-extra", "args": ["target", "add", "claude-extra", "--agent", "claude", "--config-dir", "$HOME/.claude-extra"], "dirs": ["$HOME/.claude-extra"]}
  ],
  "agents": ["bash", "no-such-agent-cli"],
  "excludes": {"claude": ["foo", "bar"]},
  "skills": [{"name": "foo", "args": ["install", "org/foo", "--all", "-y"]}],
  "plugins": [{"name": "demo", "args": ["plugin", "add", "org/demo", "--json"]}],
  "mcp": [{"name": "time", "args": ["mcp", "add", "time", "--target", "claude", "--", "time-server"]}],
  "hooks": [{"name": "rtk", "args": ["hooks", "add", "rtk", "--file", "/dev/null"]}]
}
EOF

fails=0
check() {
	if eval "$2"; then echo "PASS  $1"; else
		echo "FAIL  $1"
		fails=1
	fi
}
run() {
	: >"$FAKE_LOG"
	set +e
	python3 modules/tools/skillshare/reconcile.py "$fake" "$decl" "$@" 2>"$tmp/err"
	rc=$?
	set -e
}
adds() { grep -cE '^(target add|target .* --add-exclude|install|plugin add|mcp add|hooks add|hooks edit) ' "$FAKE_LOG" || true; }
synced() { grep -qx 'sync --all' "$FAKE_LOG" && grep -qx 'sync plugins' "$FAKE_LOG"; }

run
check "first run initialises the mutable config" '[[ -f $XDG_CONFIG_HOME/skillshare/config.yaml && ! -L $XDG_CONFIG_HOME/skillshare/config.yaml ]]'
check "first run adds every missing entry" '[[ $(adds) == 7 ]]'
check "first run creates target directories" '[[ -d $HOME/.claude/skills && -d $HOME/.claude-extra ]]'
check "first run syncs resources then plugins" 'synced && [[ $(grep -n "sync" "$FAKE_LOG" | tail -1) == *"sync plugins" ]]'
check "first run succeeds" '[[ $rc == 0 ]]'
check "missing update policy does not update resources" '! grep -q -e "^plugin update " -e "^update " "$FAKE_LOG"'
check "first run adds every exclude of a target in one call" 'grep -qx "target claude --add-exclude foo --add-exclude bar" "$FAKE_LOG"'
check "first run adds excludes after targets" '[[ $(grep -n "" "$FAKE_LOG" | grep -m1 -e "--add-exclude" | cut -d: -f1) -gt $(grep -n "^target add" "$FAKE_LOG" | tail -1 | cut -d: -f1) ]]'
check "declared hooks take over their agent entries before sync" '[[ $(grep -n -e "^hooks sync rtk --replace$" -e "^sync --all$" "$FAKE_LOG" | cut -d: -f2- | tr "\n" ,) == "hooks sync rtk --replace,sync --all," ]]'
check "missing agent CLIs are named before plugin sync" 'grep -q "no-such-agent-cli" "$tmp/err" && ! grep -q "skillshare: warning: .*bash" "$tmp/err"'

echo "user: edited" >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run
check "second run adds nothing" '[[ $(adds) == 0 ]]'
check "second run does not re-init" '! grep -q "^init" "$FAKE_LOG"'
check "second run still syncs" 'synced'
check "second run keeps the mutable config" '[[ $(cat "$XDG_CONFIG_HOME/skillshare/config.yaml") == "user: edited" ]]'

sed -i.bak '/^claude:foo$/d' "$FAKE_STATE/filter"
run
check "a missing exclude is added alone" '[[ $(adds) == 1 ]] && grep -qx "target claude --add-exclude foo" "$FAKE_LOG"'

sed -i.bak '/^demo$/d' "$FAKE_STATE/plugin"
echo "org/demo" >"$FAKE_FAIL"
before=$(cat "$XDG_CONFIG_HOME/skillshare/config.yaml")
run
check "add failure warns" 'grep -q "warning" "$tmp/err"'
check "add failure leaves config untouched" '[[ $(cat "$XDG_CONFIG_HOME/skillshare/config.yaml") == "$before" ]]'
check "add failure still syncs and succeeds" 'synced && [[ $rc == 0 ]]'

echo "sync" >"$FAKE_FAIL"
run
check "sync failure attempts both syncs and fails" 'synced && [[ $rc != 0 ]]'

echo "hooksync" >"$FAKE_FAIL"
run
check "hook takeover failure warns, still syncs and fails" 'grep -q "warning: .*rtk" "$tmp/err" && synced && [[ $rc != 0 ]]'

: >"$FAKE_FAIL"
run --no-sync
check "--no-sync skips syncing" '! grep -q -e "^sync" -e "^hooks sync" "$FAKE_LOG" && [[ $rc == 0 ]]'

# Fresh installs: real 0.25.12 prints keyed empty listings
# ({"targets":[]}, [], {"packages":{}}, {"servers":[]}, {"source":{"entries":{}}}),
# but a null or keyless listing must not stop the first add either.
for shape in keyed null nokey; do
	rm -rf "$FAKE_STATE" "$XDG_CONFIG_HOME/skillshare" && mkdir -p "$FAKE_STATE"
	if [[ $shape == keyed ]]; then unset FAKE_EMPTY; else export FAKE_EMPTY=$shape; fi
	run
	check "$shape empty listing still adds every entry" '[[ $(adds) == 7 ]] && ! grep -q "could not list" "$tmp/err"'
done
unset FAKE_EMPTY

# Adding a new profile must bind an already-managed plugin without touching
# existing (even disabled) bindings or changing the user's source/ref.
jq '.plugins[0].args += ["--target", "claude", "--target", "codex"]' "$decl" >"$tmp/expanded.json"
mv "$tmp/expanded.json" "$decl"
echo demo >"$FAKE_STATE/plugin"
printf 'demo:claude\ndemo:pi\n' >"$FAKE_STATE/binding"
export FAKE_PLUGIN_SOURCE=org/custom FAKE_SOURCE_REF=stable FAKE_DISABLED_TARGET=claude
run --no-sync
check "existing plugin gains only the missing binding from its saved source" 'grep -qx "plugin add org/custom --plugin demo --name demo --source-ref stable --target codex --json" "$FAKE_LOG" && grep -qx "demo:codex" "$FAKE_STATE/binding"'
check "existing and undeclared plugin bindings are preserved" '[[ $(wc -l <"$FAKE_STATE/binding" | tr -d " ") == 3 ]] && grep -qx "demo:claude" "$FAKE_STATE/binding" && grep -qx "demo:pi" "$FAKE_STATE/binding"'
run
check "complete plugin bindings are not re-added" '! grep -q "^plugin add " "$FAKE_LOG" && synced'
sed -i.bak '/^demo:codex$/d' "$FAKE_STATE/binding"
echo "demo:codex" >"$FAKE_FAIL"
run
check "binding failure warns and still syncs without removing existing bindings" 'grep -q "warning.*demo" "$tmp/err" && synced && grep -qx "demo:claude" "$FAKE_STATE/binding" && ! grep -qx "demo:codex" "$FAKE_STATE/binding"'
: >"$FAKE_FAIL"
run
check "failed plugin bindings are retried next time" 'grep -qx "demo:codex" "$FAKE_STATE/binding"'

# OpenCode V2 loads a plugin directory, not the index.js file URL Skillshare writes.
plugin_root="$tmp/state/skillshare/plugins/skillshare-demo/content/dist/plugins/codebase"
mkdir -p "$plugin_root"
printf 'export default {}\n' >"$plugin_root/index.js"
oc_home="$tmp/oc"
jq --arg dir "$oc_home" '.opencodeConfigDirs = [$dir]' "$decl" >"$tmp/opencode.json"
mv "$tmp/opencode.json" "$decl"
run --no-sync
check "empty OpenCode config directory is seeded with opencode.jsonc before Skillshare runs" '[[ -f $oc_home/opencode.jsonc && ! -e $oc_home/opencode.json ]]'
rm -f "$oc_home/opencode.jsonc"
file_url="file://$plugin_root/index.js"
dir_url="file://$plugin_root"
python3 -c 'import json,sys; json.dump({"provider":{"keep":True},"plugins":[sys.argv[1]]}, open(sys.argv[2],"w"))' "$file_url" "$oc_home/opencode.json"
run --no-sync
check "reconcile registers OpenCode directories even without sync" '[[ $rc == 0 ]]'
check "OpenCode plugin file URL gains its directory" 'python3 -c "import json,sys; data=json.load(open(sys.argv[1])); assert data[\"provider\"]=={\"keep\":True}; assert data[\"plugins\"]==[sys.argv[2], sys.argv[3]]" "$oc_home/opencode.json" "$file_url" "$dir_url"'
python3 modules/tools/skillshare/opencode-plugins.py "$oc_home"
check "OpenCode plugin directory registration is idempotent" 'python3 -c "import json,sys; assert json.load(open(sys.argv[1]))[\"plugins\"]==[sys.argv[2], sys.argv[3]]" "$oc_home/opencode.json" "$file_url" "$dir_url"'
python3 -c 'import json,sys; json.dump({"plugins":[sys.argv[1]]}, open(sys.argv[2],"w"))' "$dir_url" "$oc_home/opencode.json"
python3 modules/tools/skillshare/opencode-plugins.py "$oc_home"
check "native OpenCode plugin directory URL is preserved" 'python3 -c "import json,sys; assert json.load(open(sys.argv[1]))[\"plugins\"]==[sys.argv[2]]" "$oc_home/opencode.json" "$dir_url"'
stale_dir_url="file://$tmp/state/skillshare/plugins/skillshare-gone/content/dist/plugins/gone"
python3 -c 'import json,sys; json.dump({"plugins":[sys.argv[1], sys.argv[2]]}, open(sys.argv[3],"w"))' "$dir_url" "$stale_dir_url" "$oc_home/opencode.json"
python3 modules/tools/skillshare/opencode-plugins.py "$oc_home"
check "missing OpenCode plugin directory is pruned" 'python3 -c "import json,sys; assert json.load(open(sys.argv[1]))[\"plugins\"]==[sys.argv[2]]" "$oc_home/opencode.json" "$dir_url"'

jq '.updateOnActivation = false' "$decl" >"$tmp/policy.json"
mv "$tmp/policy.json" "$decl"
run
check "disabled update policy leaves updates explicit" '! grep -q -e "^plugin update " -e "^update " "$FAKE_LOG" && synced && [[ $rc == 0 ]]'
run --update
check "--update updates before synchronization despite the policy" '[[ $(grep -E "^(plugin update |update |sync )" "$FAKE_LOG" | tr "\n" ,) == "plugin update --all --global --json,update --all --global --json,sync --all,sync plugins," ]] && [[ $rc == 0 ]]'
run --no-sync --update
check "--update combines with --no-sync" 'grep -qx "plugin update --all --global --json" "$FAKE_LOG" && ! grep -q "^sync " "$FAKE_LOG" && [[ $rc == 0 ]]'
run --bogus
check "an unknown option fails before touching skillshare" '[[ $rc == 2 ]] && [[ ! -s $FAKE_LOG ]]'
jq '.updateOnActivation = true' "$decl" >"$tmp/policy.json"
mv "$tmp/policy.json" "$decl"
run
check "opted-in updates run before synchronization with normal safeguards" '[[ $(grep -E "^(plugin update |update |sync )" "$FAKE_LOG" | tr "\n" ,) == "plugin update --all --global --json,update --all --global --json,sync --all,sync plugins," ]] && [[ $rc == 0 ]]'
run --no-sync
check "update policy is independent of sync policy" 'grep -qx "plugin update --all --global --json" "$FAKE_LOG" && grep -qx "update --all --global --json" "$FAKE_LOG" && ! grep -q "^sync " "$FAKE_LOG" && [[ $rc == 0 ]]'
for failure in pluginupdate skillupdate; do
	echo "$failure" >"$FAKE_FAIL"
	python3 -c 'import json,sys; json.dump({"plugins":[sys.argv[1]]}, open(sys.argv[2],"w"))' "$file_url" "$oc_home/opencode.json"
	run
	check "$failure warns and still attempts both updates and synchronization" '[[ $rc != 0 ]] && grep -q "warning: .*update" "$tmp/err" && grep -qx "plugin update --all --global --json" "$FAKE_LOG" && grep -qx "update --all --global --json" "$FAKE_LOG" && synced'
	check "$failure still repairs OpenCode registrations" 'python3 -c "import json,sys; assert json.load(open(sys.argv[1]))[\"plugins\"]==[sys.argv[2], sys.argv[3]]" "$oc_home/opencode.json" "$file_url" "$dir_url"'
done

: >"$FAKE_FAIL"
ro_store="$tmp/ro-store/rex"
mkdir -p "$ro_store" "$XDG_CONFIG_HOME/skillshare/skills/rex"
printf -- '---\nname: rex\nmetadata:\n  rex-stub: "2"\n---\n' >"$ro_store/SKILL.md"
chmod 0444 "$ro_store/SKILL.md"
chmod 0555 "$ro_store" "$XDG_CONFIG_HOME/skillshare/skills/rex"
jq --arg src "$ro_store" '.skills += [{"name": "rex", "args": ["install", $src, "-y"]}]' "$decl" >"$tmp/rex.json"
mv "$tmp/rex.json" "$decl"
mkdir -p "$HOME/.claude/skills/rex" "$HOME/.agents/skills/rex" "$HOME/.claude-extra/skills/rex"
printf -- '---\nname: rex\nmetadata:\n  rex-stub: "2"\n---\n' >"$HOME/.claude/skills/rex/SKILL.md"
printf -- '---\nname: rex\nmetadata:\n  rex-stub: "2"\n---\n' >"$HOME/.agents/skills/rex/SKILL.md"
printf -- '---\nname: rex\n---\nuser custom skill\n' >"$HOME/.claude-extra/skills/rex/SKILL.md"
run
chmod 0755 "$ro_store"
check "reconcile stages read-only store skill dir as writable and repairs 0555 destination" '[[ -w $XDG_CONFIG_HOME/skillshare/skills/rex && -w $XDG_CONFIG_HOME/skillshare/.nix-sources/rex/SKILL.md ]] && grep -qx "install $XDG_CONFIG_HOME/skillshare/.nix-sources/rex -y" "$FAKE_LOG"'
check "reconcile removes imperative rex-stub skill dirs (including ~/.agents/skills) before sync while keeping non-stub dirs" '[[ ! -e $HOME/.claude/skills/rex && ! -e $HOME/.agents/skills/rex && -f $HOME/.claude-extra/skills/rex/SKILL.md ]]'
chmod 0555 "$ro_store"
run --no-sync
check "unchanged read-only store skill is not reinstalled" '! grep -q "^install " "$FAKE_LOG"'
chmod 0755 "$ro_store" && chmod 0644 "$ro_store/SKILL.md"
printf -- '---\nname: rex\nmetadata:\n  rex-stub: "2"\n---\nupdated\n' >"$ro_store/SKILL.md"
chmod 0444 "$ro_store/SKILL.md" && chmod 0555 "$ro_store"
run --no-sync
chmod 0755 "$ro_store"
check "changed read-only store skill is restaged and force-reinstalled" 'grep -qx "install $XDG_CONFIG_HOME/skillshare/.nix-sources/rex -y --force" "$FAKE_LOG" && grep -qx "updated" "$XDG_CONFIG_HOME/skillshare/.nix-sources/rex/SKILL.md"'

hook_file="$tmp/rex-hook.json"
printf '{"bindings":{"claude":{"events":{"SessionStart":[{"hooks":[{"type":"command","command":"rex --feature-session-naming=false"}]}]}}}}' >"$hook_file"
jq --arg hf "$hook_file" '.hooks += [{"name": "rex", "args": ["hooks", "add", "rex", "--file", $hf]}]' "$decl" >"$tmp/hook.json"
mv "$tmp/hook.json" "$decl"
run --no-sync
check "new hook with definition file is added" 'grep -qx "hooks add rex --file $hook_file" "$FAKE_LOG"'
run --no-sync
check "unchanged hook definition is not edited" '! grep -qE "^hooks (add|edit) " "$FAKE_LOG"'
printf '{"bindings":{"claude":{"events":{"SessionStart":[{"hooks":[{"type":"command","command":"rex"}]}]}}}}' >"$hook_file"
run --no-sync
check "changed hook definition is updated via hooks edit" 'grep -qx "hooks edit rex --file $hook_file" "$FAKE_LOG"'

# MCP reconciliation: new servers get options; existing servers reconcile
# options-only changes in place and CLI-field changes via `mcp edit`.
jq '.mcp += [{"name": "oauthsrv", "args": ["mcp", "add", "oauthsrv", "--url", "https://x.invalid/mcp"], "options": {"claude": {"oauth": {"clientId": "id", "callbackPort": 8765}}}}]' "$decl" >"$tmp/opts.json"
mv "$tmp/opts.json" "$decl"
printf 'mcp:\n  servers:\n    oauthsrv:\n      url: https://x.invalid/mcp\n' >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "a newly added MCP server gets its declared options" '[[ $(yq -o=json -I=0 ".mcp.servers.oauthsrv.options" "$XDG_CONFIG_HOME/skillshare/config.yaml") == "{\"claude\":{\"oauth\":{\"clientId\":\"id\",\"callbackPort\":8765}}}" ]]'
run --no-sync
check "an unchanged MCP server is not edited again" '! grep -q "^mcp edit oauthsrv" "$FAKE_LOG"'
yq -i "del(.mcp.servers.oauthsrv.options)" "$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "an existing MCP server with drifted options is reconciled in place without mcp edit" '[[ $(yq -o=json -I=0 ".mcp.servers.oauthsrv.options" "$XDG_CONFIG_HOME/skillshare/config.yaml") == "{\"claude\":{\"oauth\":{\"clientId\":\"id\",\"callbackPort\":8765}}}" ]] && ! grep -q "^mcp edit oauthsrv" "$FAKE_LOG"'
jq '(.mcp[] | select(.name == "oauthsrv")).args = ["mcp", "add", "oauthsrv", "--target", "claude", "--url", "https://y.invalid/mcp", "--pi-options", "{\"oauth\":{\"clientId\":\"id\"}}"]' "$decl" >"$tmp/opts.json"
mv "$tmp/opts.json" "$decl"
run --no-sync
check "an existing MCP server with changed args is updated via mcp edit" 'grep -qx "mcp edit oauthsrv --target claude --url https://y.invalid/mcp --pi-options {\"oauth\":{\"clientId\":\"id\"}}" "$FAKE_LOG"'
jq '(.mcp[] | select(.name == "oauthsrv")).options = {} | (.mcp[] | select(.name == "oauthsrv")).args = ["mcp", "add", "oauthsrv", "--url", "https://x.invalid/mcp"]' "$decl" >"$tmp/opts.json"
mv "$tmp/opts.json" "$decl"
printf 'mcp:\n  servers:\n    oauthsrv:\n      url: https://x.invalid/mcp\n      piOptions:\n        oauth:\n          clientId: id\n      options:\n        claude:\n          oauth:\n            clientId: id\n' >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "removing declared MCP options and piOptions clears them from config.yaml" 'grep -qx "mcp edit oauthsrv --url https://x.invalid/mcp" "$FAKE_LOG" && [[ $(yq ".mcp.servers.oauthsrv.options" "$XDG_CONFIG_HOME/skillshare/config.yaml") == null && $(yq ".mcp.servers.oauthsrv.piOptions" "$XDG_CONFIG_HOME/skillshare/config.yaml") == null ]]'

# Target reconciliation: drifted config_dir/path replaces the target.
printf 'targets:\n  claude:\n    path: %s\n  claude-extra:\n    agent: claude\n    config_dir: %s\n' "$HOME/.claude/skills" "$HOME/.old-extra" >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "target with drifted config_dir is removed and re-added while unchanged target is skipped" 'grep -qx "target remove claude-extra" "$FAKE_LOG" && grep -qx "target add claude-extra --agent claude --config-dir $HOME/.claude-extra" "$FAKE_LOG" && ! grep -q "target remove claude$" "$FAKE_LOG"'

# Nested skills.path schema (current skillshare config.yaml format).
printf 'targets:\n  claude:\n    skills:\n      path: %s\n' "$HOME/.claude/skills" >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "unchanged target using nested skills.path is not replaced" '! grep -q "target remove claude$" "$FAKE_LOG"'

printf 'targets:\n  claude:\n    skills:\n      path: %s\n' "$HOME/.old-claude/skills" >"$XDG_CONFIG_HOME/skillshare/config.yaml"
run --no-sync
check "target with drifted nested skills.path is replaced" 'grep -qx "target remove claude" "$FAKE_LOG" && grep -qx "target add claude $HOME/.claude/skills" "$FAKE_LOG"'

# Multi-skill `--skill a,b,c` reconciliation: installs only newly added skills.
jq '.skills += [{"name": "s1", "args": ["install", "org/bundle", "--skill", "s1,s2"]}]' "$decl" >"$tmp/multi.json"
mv "$tmp/multi.json" "$decl"
run --no-sync
check "multi-skill bundle installs all declared skills on first run" 'grep -qx "install org/bundle --skill s1,s2" "$FAKE_LOG"'
run --no-sync
check "complete multi-skill bundle is not reinstalled" '! grep -q "^install org/bundle" "$FAKE_LOG"'
jq '(.skills[] | select(.name == "s1")).args = ["install", "org/bundle", "--skill", "s1,s2,s3"]' "$decl" >"$tmp/multi.json"
mv "$tmp/multi.json" "$decl"
run --no-sync
check "multi-skill bundle installs only newly added skills" 'grep -qx "install org/bundle --skill s3" "$FAKE_LOG"'

# Target-to-CLI binary mapping: antigravity-cli resolves to `agy` on PATH.
jq '.agents = ["antigravity-cli"]' "$decl" >"$tmp/agy.json"
mv "$tmp/agy.json" "$decl"
mkdir -p "$tmp/bin-with-agy"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/bin-with-agy/agy"
chmod +x "$tmp/bin-with-agy/agy"
saved_path="$PATH"
PATH="$tmp/bin-with-agy:$saved_path" run
check "antigravity-cli does not warn when agy is on PATH" '! grep -q "plugin sync needs" "$tmp/err"'
mkdir -p "$tmp/bin-no-agy"
for tool in python3 yq jq; do
	ln -sf "$(command -v "$tool")" "$tmp/bin-no-agy/$tool"
done
PATH="$tmp/bin-no-agy:/usr/bin:/bin" run
check "antigravity-cli warns about missing agy when agy is not on PATH" 'grep -q "plugin sync needs \`agy\` on PATH" "$tmp/err"'
PATH="$saved_path"

exit "$fails"
