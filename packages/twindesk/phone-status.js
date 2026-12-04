
// flake_public (packages/twindesk/default.nix): the phone's state for desktop widgets, in
// $XDG_RUNTIME_DIR/twindesk-status.json. Written through a rename so readers never see half a file.
let lastPhoneStatus = '';
function writePhoneStatus(s) {
  const dir = process.env.XDG_RUNTIME_DIR;
  if (!dir) return;
  const fs = require('fs');
  const file = require('path').join(dir, 'twindesk-status.json');
  const c = s.phone && s.phone.connected;
  const info = (c && s.phone.info) || {};
  const now = c && s.phoneMedia && s.phoneMedia.now;
  const text = JSON.stringify({
    connected: !!c,
    name: c ? c.name : '',
    os: c ? c.os : '',
    model: [info.maker, info.model].filter(Boolean).join(' '),
    battery: info.battery == null ? null : info.battery,
    charging: !!info.charging,
    transport: c ? (c.usb ? 'usb' : 'wireless') : '',
    media: now ? { title: now.title, artist: now.artist, app: now.appName || now.app, playing: now.playing } : null,
  }) + '\n';
  if (text === lastPhoneStatus) return;
  if (!lastPhoneStatus) process.on('exit', () => { try { fs.unlinkSync(file); } catch (e) {} });
  lastPhoneStatus = text;
  const tmp = `${file}.${process.pid}.tmp`;
  try {
    fs.writeFileSync(tmp, text, { mode: 0o600 });
    fs.renameSync(tmp, file);
  } catch (e) {}
}
