"""Every copied setting survives a Brave restart with a non-default value.

python3 flip.py prepare DEFAULTS.json KEYS.tsv SOURCE_PREFS   set each to a value other than Brave's default
python3 flip.py check EFFECTIVE.json KEYS.tsv SOURCE_PREFS    Brave reports exactly those values in the copy
DEFAULTS.json and EFFECTIVE.json are chrome://prefs-internals dumps.
"""
import json, sys

def leaf(x):
    return x['value'] if isinstance(x, dict) and 'metadata' in x and 'value' in x else {k: leaf(v) for k, v in x.items()}

def lookup(d, path):
    """prefs-internals entry for a path: (value, metadata) or None."""
    x = d
    for i, k in enumerate(path):
        if not isinstance(x, dict) or k not in x:
            return None
        x = x[k]
        if isinstance(x, dict) and 'metadata' in x and 'value' in x:
            rest = path[i + 1:]
            v = x['value']
            for r in rest:
                if not isinstance(v, dict) or r not in v:
                    return (None, x['metadata'])
                v = v[r]
            return (v, x['metadata'])
    return (leaf(x), [])

SPECIAL = {
    'webrtc.ip_handling_policy': 'disable_non_proxied_udp',
    'intl.accept_languages': 'en-GB,en,fr',
    'intl.selected_languages': 'en-GB,en,fr',
    'translate_blocked_languages': ['en', 'fr'],
    'brave.sidebar.hidden_built_in_items': [1, 2],
    'brave.new_tab_page.background': {'random': False, 'selected_value': '#5B5C63', 'type': 'color'},
    'net.network_prediction_options': 0,
    'brave.wallet.default_wallet2': 1,
    'brave.wallet.default_solana_wallet': 1,
    'brave.tabs.hover_mode': 0,
    'brave.sidebar.sidebar_show_option': 1,
    'bookmark_bar.visibility_state': 2,
    'profile.cookie_controls_mode': 2,
}

def flipped(path, default):
    k = '.'.join(path)
    if path[-1] == '*,*':                       # Shields default: allow (1) <-> block (2)
        return {'setting': 1 if default == 2 else 2}
    if k in SPECIAL:
        return SPECIAL[k]
    if path[:2] == ['profile', 'default_content_setting_values']:
        return 2 if default != 2 else 1          # allow 1, block 2, ask 3
    if isinstance(default, bool):
        return not default
    if default is None:
        return True                              # not registered here (e.g. VPN): try a boolean
    raise SystemExit('no flipped value for ' + k + ' (default ' + json.dumps(default) + ')')

def put(o, path, v):
    for k in path[:-1]:
        o = o.setdefault(k, {})
    o[path[-1]] = v

def same(a, b):
    """Equal with the same JSON types throughout (False is not 0, 1 is not 1.0)."""
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    return a == b

def keys(f):
    return [json.loads(l.split('\t', 1)[1]) for l in open(f) if l.strip()]

def main():
    op, dump, keysf, src = sys.argv[1:5]
    d = json.load(open(dump))
    if op == 'prepare':
        prefs = json.load(open(src)); plan = {}
        for path in keys(keysf):
            got = lookup(d, path)
            default = got[0] if got else None
            if path[-1] == '*,*':
                default = (default or {}).get('setting') if isinstance(default, dict) else None
            v = flipped(path, default)
            put(prefs, path, v); plan['.'.join(path)] = v
        json.dump(prefs, open(src, 'w'))
        json.dump(plan, open(src + '.plan', 'w'))
        print('set', len(plan), 'settings to non-default values')
    else:
        plan = json.load(open(src + '.plan')); bad = []; unregistered = []
        for path in keys(keysf):
            want = plan['.'.join(path)]
            got = lookup(d, path)
            if got is None:
                unregistered.append('.'.join(path)); continue
            v, meta = got
            if path[-1] == '*,*':
                v = v.get('setting') if isinstance(v, dict) else v; want = want['setting']
            # Same type and value (False is not 0), set by the user, not a default.
            if v is None or not same(v, want) or 'user_controlled' not in meta:
                bad.append('%s: wanted %s, Brave reports %s %s' % ('.'.join(path), json.dumps(want), json.dumps(v), meta))
        for u in unregistered:
            print('NOT REGISTERED in this Brave:', u)
        for b in bad:
            print('NOT KEPT:', b)
        print(len(plan) - len(bad) - len(unregistered), 'of', len(plan), 'settings kept after a restart')
        sys.exit(1 if bad or unregistered else 0)

main()
