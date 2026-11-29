#!/bin/bash
# End-to-end test of brave-setup against a real Brave in a new scratch folder.
# Usage: .github/test.sh [new-scratch-dir]. Needs Brave, node (22+) and python3.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); TOOL="$HERE/../brave-setup"
W=${1:-$(mktemp -d)}; UD="$W/ud"
[ ! -e "$UD" ] || { echo "FAIL: $UD already exists; use a new scratch folder" >&2; exit 1; }
mkdir -p "$UD"
APP=${BRAVE_APP:-/Applications/Brave Browser.app}; BIN="$APP/Contents/MacOS/Brave Browser"
export BRAVE_USER_DATA_DIR="$UD" BRAVE_SETUP_YES=1 BRAVE_APP="$APP"
fail() { echo "FAIL: $*" >&2; exit 1; }
# brave DIR [extra args]: start Brave headless on profile DIR (until stopped).
brave() { local d=$1; shift; "$BIN" --headless=new --user-data-dir="$UD" --profile-directory="$d" --no-first-run --use-mock-keychain "$@" about:blank >/dev/null 2>&1 & }
stop() { kill -TERM "$1"; wait "$1" || true; }
create() { brave "$1"; local p=$!; for _ in $(seq 60); do [ -f "$UD/$1/Preferences" ] && break; sleep 1; done; sleep 3; stop $p; }
# effective DIR OUT: Brave's own view of that profile's settings after a restart.
# The debugging port is chosen by this Brave and read from its own data folder,
# so the check can never talk to another Brave running on the same Mac.
effective() {
  [ ! -e "$UD/DevToolsActivePort" ] || mv "$UD/DevToolsActivePort" "$W/DevToolsActivePort.old"
  brave "$1" --remote-debugging-port=0; local p=$! port=""
  for _ in $(seq 60); do port=$(head -n 1 "$UD/DevToolsActivePort" 2>/dev/null || true); [ -n "$port" ] && break; sleep 1; done
  [ -n "$port" ] || { stop $p; fail "Brave did not open a debugging port"; }
  lsof -a -p "$p" -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null || { stop $p; fail "port $port is not this Brave's"; }
  node "$HERE/prefs.mjs" "$port" "$2"; stop $p
}
py() { python3 -I -c "$@"; }
dir_of() { py "import json;c=json.load(open('$UD/Local State'))['profile']['info_cache'];print([k for k,v in c.items() if v['name']=='$1'][0])"; }

echo "== a fresh Brave with two profiles"
create Default
create Other
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); p=d['profile']
p['last_used']='Default'; p['last_active_profiles']=['Default']; p.pop('show_picker_on_startup',None)
p['info_cache']['Other']['name']='Other'; json.dump(d,open(f,'w'))" "$UD/Local State"

echo "== source settings: local layer, synced layer, Shields default, custom background"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f))
def put(o,path,v):
    for k in path[:-1]: o=o.setdefault(k,{})
    o[path[-1]]=v
put(d,['brave','ai_chat','show_toolbar_button'],False)
put(d,['brave','location_bar_is_wide'],True)
put(d,['brave','wallet','default_wallet2'],1)
put(d,['profile','default_content_setting_values','brave_remember_1p_storage'],2)
put(d,['account_values','profile','cookie_controls_mode'],2)
put(d,['profile','cookie_controls_mode'],0)
put(d,['account_values','profile','default_content_setting_values','httpsUpgrades'],2)
put(d,['profile','content_settings','exceptions','shieldsAds','*,*'],{'last_modified':'13440000000000000','setting':1})
put(d,['profile','content_settings','exceptions','shieldsAds','[*.]example.org,*'],{'setting':1})
put(d,['account_values','translate_blocked_languages'],['en','ru'])
put(d,['intl','accept_languages'],'en-GB,en,ru'); put(d,['intl','selected_languages'],'en-GB,en,ru')
put(d,['brave','new_tab_page','background'],{'type':'custom_image','selected_value':'x.png','random':False})
put(d,['sync','has_setup_completed'],True); put(d,['sync','keep_everything_synced'],True)
put(d,['brave_sync_v2','seed'],'dummy-seed')
json.dump(d,open(f,'w'))" "$UD/Default/Preferences"

echo "== errors and dry run"
"$TOOL" new Personal >/dev/null 2>&1 && fail "duplicate name accepted"
"$TOOL" new X --from Nobody >/dev/null 2>&1 && fail "unknown source accepted"
"$TOOL" new X --only bogus >/dev/null 2>&1 && fail "unknown group accepted"
"$TOOL" copy --from Personal --to Personal >/dev/null 2>&1 && fail "copy to itself accepted"
"$TOOL" new X --from Personal --dry-run | grep -q 'cookie_controls_mode: 2' || fail "dry run does not show the synced value"
[ "$(py "import json;print(len(json.load(open('$UD/Local State'))['profile']['info_cache']))")" = 2 ] || fail "dry run changed something"

echo "== new profile copied from Personal"
"$TOOL" new Copy --from Personal
DIR=$(dir_of Copy)
py "
import json; p=json.load(open('$UD/Local State'))['profile']
assert p['last_used']=='Default' and p['last_active_profiles']==['Default'], (p['last_used'], p['last_active_profiles'])
assert 'show_picker_on_startup' not in p, 'picker setting appeared'
assert p['info_cache']['$DIR']['is_using_default_name'] is False" || fail "Local State not restored exactly"
effective "$DIR" "$W/copy.json"
py "
import json; d=json.load(open('$W/copy.json'))
def leaf(x):
    return x['value'] if 'metadata' in x and 'value' in x else {k: leaf(v) for k, v in x.items()}
def g(path):
    x=d
    for k in path.split('.'): x=x[k]
    return leaf(x)
exp={'brave.ai_chat.show_toolbar_button':False,'brave.location_bar_is_wide':True,'brave.wallet.default_wallet2':1,
     'profile.cookie_controls_mode':2,'translate_blocked_languages':['en','ru'],'profile.name':'Copy'}
assert g('intl.accept_languages')!='en-GB,en,ru', 'preferred languages were copied'
assert g('sync.has_setup_completed') is False, 'Brave Sync is set up in the new profile'
assert not g('brave_sync_v2.seed'), 'sync seed copied'
for k,v in exp.items():
    assert g(k)==v, (k,g(k),v)
dc=g('profile.default_content_setting_values')
assert dc.get('brave_remember_1p_storage')==2 and dc.get('httpsUpgrades')==2, dc
ex=g('profile.content_settings.exceptions')['shieldsAds']
assert ex.get('*,*',{}).get('setting')==1, ex
assert not any(k!='*,*' for k in ex), 'per-site exception copied: %s' % ex
assert g('brave.new_tab_page.background').get('type')!='custom_image'
print('effective settings ok')" || fail "copied settings not effective after restart"

echo "== copy resets settings the source left at the default"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f))
d['brave']['ai_chat'].pop('show_toolbar_button')
json.dump(d,open(f,'w'))" "$UD/Default/Preferences"
"$TOOL" copy --from Personal --to Copy --only extras
effective "$DIR" "$W/copy2.json"
py "
import json; d=json.load(open('$W/copy2.json'))
v=d['brave']['ai_chat']['show_toolbar_button']
assert v['value'] is True and 'default' in v['metadata'], v
assert d['brave']['location_bar_is_wide']['value'] is True, 'layout changed by --only extras'
print('reset ok')" || fail "absent source setting not reset"

echo "== minimal preset"
"$TOOL" new Kid
effective "$(dir_of Kid)" "$W/kid.json"
py "
import json; d=json.load(open('$W/kid.json'))
assert d['brave']['rewards']['show_brave_rewards_button_in_location_bar']['value'] is False
assert d['brave']['ai_chat']['show_toolbar_button']['value'] is False
assert d['brave']['location_bar_is_wide']['value'] is False
print('preset ok')" || fail "minimal preset not effective"
echo "== interactive: choose a source profile by number, all groups"
# Row 1 is Personal (folder Default) while another profile is named "Default".
rename() { py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); d['profile']['info_cache'][sys.argv[2]]['name']=sys.argv[3]; json.dump(d,open(f,'w'))" "$UD/Local State" "$1" "$2"; }
rename Other Default
NUM=1
# Typed answers, one at a time, through a terminal (the tool reads /dev/tty).
{ sleep 2; echo Picked; sleep 1; echo "$NUM"; sleep 1; echo; sleep 45; } |
  script -q /dev/null "$TOOL" > "$W/interactive.log" 2>&1 || { cat "$W/interactive.log"; fail "interactive run failed"; }
grep -q 'Done. Profile "Picked"' "$W/interactive.log" || { cat "$W/interactive.log"; fail "interactive run did not create the profile"; }
grep -q 'from "Personal"' "$W/interactive.log" || fail "interactive run used the wrong source"
rename Other Other

echo "== a failure after the profile is created restores Brave's startup choice"
sed 's/r=\$(js copy "\$UD" "\$src" "\$dir"/r=$(false "$UD" "$src" "$dir"/' "$TOOL" > "$W/failing-tool"
grep -q 'r=$(false "$UD" "$src" "$dir"' "$W/failing-tool" || fail "could not inject the failure"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); p=d['profile']
p['last_used']='Other'; p['last_active_profiles']=['Default','Other']; p['show_picker_on_startup']=True; json.dump(d,open(f,'w'))" "$UD/Local State"
bash "$W/failing-tool" new Broken --from Personal > "$W/failing.log" 2>&1 && fail "injected failure did not stop the run"
grep -q 'left unfinished' "$W/failing.log" || { cat "$W/failing.log"; fail "unfinished profile not reported"; }
py "
import json; p=json.load(open('$UD/Local State'))['profile']
assert p['last_used']=='Other' and p['last_active_profiles']==['Default','Other'] and p['show_picker_on_startup'] is True, p" ||
  fail "startup choice not restored after a failure"

echo "== wrong input is refused, failures are reported"
"$TOOL" new X --only constructor >/dev/null 2>&1 && fail "group name 'constructor' accepted"
"$TOOL" restore-startup --dry-run >/dev/null 2>&1 && fail "restore-startup --dry-run accepted"
# A profile that uses Brave Sync is never written.
"$TOOL" new SyncTarget >/dev/null
ST="$UD/$(dir_of SyncTarget)/Preferences"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); d['sync']={'has_setup_completed':True,'keep_everything_synced':True}
d['account_values']={'translate_blocked_languages':['de']}; json.dump(d,open(f,'w'))" "$ST"
cp "$ST" "$W/st-before"
"$TOOL" copy --from Personal --to SyncTarget >/dev/null 2>&1 && fail "copy into a synced profile accepted"
cmp -s "$ST" "$W/st-before" || fail "synced profile was changed"
# A profile named like another profile's folder: plain "Default" is ambiguous.
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); d['profile']['info_cache']['Other']['name']='Default'; json.dump(d,open(f,'w'))" "$UD/Local State"
"$TOOL" copy --from Kid --to Default >/dev/null 2>&1 && fail "ambiguous profile accepted"
"$TOOL" show folder:Default >/dev/null || fail "folder: form refused"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); d['profile']['info_cache']['Other']['name']='Other'; json.dump(d,open(f,'w'))" "$UD/Local State"
# Synced values count only while Sync is on: Other has a synced value but no Sync.
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f))
d.setdefault('account_values',{}).setdefault('profile',{})['cookie_controls_mode']=2
d.setdefault('profile',{})['cookie_controls_mode']=0; json.dump(d,open(f,'w'))" "$UD/Other/Preferences"
"$TOOL" show Other --only privacy | grep -q 'cookie_controls_mode: 0$' || fail "synced value used without Sync"
# A copy into a damaged profile fails with an error and changes nothing.
cp "$UD/$(dir_of Kid)/Preferences" "$W/kid-prefs"; printf '{' > "$UD/$(dir_of Kid)/Preferences"
"$TOOL" copy --from Personal --to Kid > "$W/broken.log" 2>&1 && { cat "$W/broken.log"; fail "copy into a damaged profile reported success"; }
grep -q '^Done' "$W/broken.log" && fail "failed copy printed Done"
[ "$(cat "$UD/$(dir_of Kid)/Preferences")" = '{' ] || fail "damaged profile was changed"
cp "$W/kid-prefs" "$UD/$(dir_of Kid)/Preferences"
# Only one run at a time.
"$TOOL" new Parallel1 > "$W/p1.log" 2>&1 & P1=$!
sleep 3
TMPDIR="$W/" BRAVE_USER_DATA_DIR="$UD/../ud" "$TOOL" new Parallel2 > "$W/p2.log" 2>&1 && fail "second run (other TMPDIR) started while the first was running"
grep -q 'already running' "$W/p2.log" || { cat "$W/p2.log"; fail "second run not refused by the lock"; }
wait $P1 || { cat "$W/p1.log"; fail "first run failed"; }

echo "== a profile renamed during the confirmation is not written"
{ sleep 4; echo y; sleep 40; } | script -q /dev/null env -u BRAVE_SETUP_YES "$TOOL" copy --from Personal --to Kid > "$W/rename.log" 2>&1 & P=$!
sleep 2; KIDDIR=$(dir_of Kid); rename "$KIDDIR" Kid-old; rename Other Kid
wait $P && { cat "$W/rename.log"; fail "copy went ahead after the target was renamed"; }
grep -q 'profiles changed' "$W/rename.log" || { cat "$W/rename.log"; fail "rename not detected"; }
rename Other Other; rename "$KIDDIR" Kid

echo "== stopping brave-setup stops all of it"
"$TOOL" new Stopped > "$W/stopped.log" 2>&1 & P=$!
sleep 5; kill -TERM $P; wait $P && fail "stopped run reported success"
sleep 25
py "
import json; c=json.load(open('$UD/Local State'))['profile']
assert not any(v.get('name')=='Stopped' for v in c['info_cache'].values()), 'the stopped run named its profile'
assert c['last_used']=='Other', c['last_used']" || { cat "$W/stopped.log"; fail "stopped run went on"; }

echo "== only the Brave using this data folder is closed"
mkdir -p "$UD extended"
"$BIN" --headless=new --user-data-dir="$UD extended" --no-first-run --use-mock-keychain about:blank >/dev/null 2>&1 & OTHER=$!
trap 'kill -TERM $OTHER 2>/dev/null || true' EXIT   # also if a check below fails
sleep 8
"$TOOL" copy --from Personal --to Kid --only translation >/dev/null
kill -0 $OTHER || fail "brave-setup closed a Brave using another data folder"
# A stale lock in this folder naming that other Brave does not make it a target.
[ ! -L "$UD/SingletonLock" ] || mv "$UD/SingletonLock" "$W/earlier-lock"
ln -s "$(hostname)-$OTHER" "$UD/SingletonLock"
"$TOOL" copy --from Personal --to Kid --only translation >/dev/null 2>&1 || true
kill -0 $OTHER || fail "brave-setup closed another Brave named by a stale lock"
mv "$UD/SingletonLock" "$W/stale-lock"
trap - EXIT
stop $OTHER

echo "== startup choice kept for later when Brave is opened during a run"
sed 's/r=\$(js copy "\$UD" "\$src" "\$dir"/"$BIN" --headless=new --user-data-dir="$UD" --no-first-run --use-mock-keychain about:blank >\/dev\/null 2>\&1 \& sleep 8; r=$(false "$UD" "$src" "$dir"/' "$TOOL" > "$W/busy-tool"
grep -q 'sleep 8; r=$(false' "$W/busy-tool" || fail "could not inject Brave starting"
bash "$W/busy-tool" new Busy --from Personal > "$W/busy.log" 2>&1 && fail "injected failure did not stop the run"
grep -q 'restore-startup' "$W/busy.log" || { cat "$W/busy.log"; fail "no restore-startup advice"; }
BUSY=$(readlink "$UD/SingletonLock"); stop "${BUSY##*-}" 2>/dev/null || kill -TERM "${BUSY##*-}"
for _ in $(seq 30); do [ -e "$UD/SingletonLock" ] || break; sleep 1; done
"$TOOL" restore-startup
py "
import json; p=json.load(open('$UD/Local State'))['profile']
assert p['last_used']=='Other' and p['last_active_profiles']==['Default','Other'] and p['show_picker_on_startup'] is True, p" ||
  fail "startup choice not restored by restore-startup"

echo "== numbers of any length are kept; broken text is refused"
KP="$UD/$(dir_of Kid)/Preferences"; cp "$KP" "$W/kid-prefs2"
LONG=0.12345678901234567890123456789012345678901234567890123456789012345678901234567890
printf '{"x_long":%s,' "$LONG" > "$W/kp"; tail -c +2 "$W/kid-prefs2" >> "$W/kp"; cp "$W/kp" "$KP"
"$TOOL" copy --from Personal --to Kid --only translation >/dev/null || fail "a long number was refused"
grep -qF "\"x_long\":$LONG" "$KP" || fail "a long number was changed"
printf '{"x_bad":"\\ud800",' > "$W/kp"; tail -c +2 "$W/kid-prefs2" >> "$W/kp"; cp "$W/kp" "$KP"
"$TOOL" show Kid >/dev/null 2>&1 && fail "a lone surrogate was accepted"
cp "$W/kid-prefs2" "$KP"

echo "== copying leaves other settings exactly as they were (2.0 stays 2.0)"
py "
import json,sys; f=sys.argv[1]; d=json.load(open(f)); d.setdefault('dom_distiller',{})['font_scale']=2.0; json.dump(d,open(f,'w'))" "$UD/$(dir_of Kid)/Preferences"
grep -q '"font_scale": 2.0' "$UD/$(dir_of Kid)/Preferences" || fail "test setup: 2.0 not written"
"$TOOL" copy --from Personal --to Kid --only privacy,layout
grep -Eq '"font_scale": ?2\.0[,}]' "$UD/$(dir_of Kid)/Preferences" || fail "2.0 rewritten as $(grep -Eo '"font_scale": ?[0-9.]+' "$UD/$(dir_of Kid)/Preferences")"
effective "$(dir_of Kid)" "$W/kid-scale.json"
py "
import json; v=json.load(open('$W/kid-scale.json'))['dom_distiller']['font_scale']
assert v['value']==2.0 and 'user_controlled' in v['metadata'], v
print('unrelated setting kept')" || fail "unrelated decimal setting reset by Brave after the copy"

echo "== every copied setting, set away from its default, survives a restart in the copy"
create Flip
effective Flip "$W/flip-defaults.json"
"$TOOL" keys > "$W/keys.tsv"
python3 -I "$HERE/flip.py" prepare "$W/flip-defaults.json" "$W/keys.tsv" "$UD/Flip/Preferences"
"$TOOL" new FlipCopy --from Flip
effective "$(dir_of FlipCopy)" "$W/flip-copy.json"
python3 -I "$HERE/flip.py" check "$W/flip-copy.json" "$W/keys.tsv" "$UD/Flip/Preferences" || fail "some copied settings were not kept"
echo "All tests passed."
