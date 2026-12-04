// Runs phone-status.js on its own: a connected phone is written in full, a disconnected one as not connected.
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const sandbox = { require, process };
vm.runInNewContext(fs.readFileSync(process.argv[2], 'utf8'), sandbox);
const file = path.join(process.env.XDG_RUNTIME_DIR, 'twindesk-status.json');
const read = () => JSON.parse(fs.readFileSync(file, 'utf8'));

sandbox.writePhoneStatus({
  phone: { connected: { name: 'Pixel', os: 'android', usb: true }, info: { maker: 'Google', model: 'Pixel 8', battery: 81, charging: true } },
  phoneMedia: { now: { title: 'Song', artist: 'Artist', appName: 'YouTube Music', playing: true } },
});
assert.deepStrictEqual(read(), {
  connected: true, name: 'Pixel', os: 'android', model: 'Google Pixel 8', battery: 81, charging: true, transport: 'usb',
  media: { title: 'Song', artist: 'Artist', app: 'YouTube Music', playing: true },
});

sandbox.writePhoneStatus({ phone: { connected: null, info: { battery: 50 } }, phoneMedia: null });
assert.deepStrictEqual(read(), {
  connected: false, name: '', os: '', model: '', battery: null, charging: false, transport: '', media: null,
});
assert.deepStrictEqual(fs.readdirSync(process.env.XDG_RUNTIME_DIR), ['twindesk-status.json']);
