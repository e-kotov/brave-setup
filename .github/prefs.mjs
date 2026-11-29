// node prefs.mjs PORT OUT.json: save chrome://prefs-internals (the profile's
// effective settings, as Brave reports them) from a Brave started with
// --remote-debugging-port=PORT.
import fs from 'node:fs';
const [port, out] = process.argv.slice(2);
const tab = await (await fetch(`http://127.0.0.1:${port}/json/new?chrome://prefs-internals`, { method: 'PUT' })).json();
const ws = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise(r => (ws.onopen = r));
await new Promise(r => setTimeout(r, 3000));
const reply = new Promise(r => (ws.onmessage = e => r(JSON.parse(e.data))));
ws.send(JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { expression: 'document.body.innerText', returnByValue: true } }));
const m = await reply;
JSON.parse(m.result.result.value);
fs.writeFileSync(out, m.result.result.value);
ws.close();
