// The signed app leaves updates to HarmonyOS. Wrap just the desktop
// update controls in the HAP's embedded UI, keeping upstream rows intact.
const fs = require("node:fs");
const path = require("node:path");
const source = path.resolve("internal/gui/assets/app.js");
const output = path.resolve(process.argv[2], "app.js");
const js = fs.readFileSync(source, "utf8");
const first = [...js.matchAll(/^  renderUpdate\(row\(t\("Version"\), "", s\.version\)\);$/gm)];
const last = [...js.matchAll(/^  modDraw\("renderUpdateMirror", .*\);$/gm)];
if (first.length !== 1 || last.length !== 1 || last[0].index <= first[0].index) {
  throw new Error("Check the boundaries of the desktop update controls in app.js");
}
const start = first[0].index;
const end = last[0].index + last[0][0].length;
const controls = js.slice(start, end).replace(/^/gm, "  ");
fs.writeFileSync(output, js.slice(0, start) + `  const manager = window.bootPrefs?.bundleManager;
  if (manager) {
    row(t("Version"), updateStuck({ packaged: { manager } }), s.version);
  } else {
${controls}
  }` + js.slice(end));
fs.writeFileSync(path.join(process.argv[2], "overlay.json"), JSON.stringify({ Replace: { [source]: output } }));
