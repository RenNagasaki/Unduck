#!/usr/bin/env node
// Prüfkommando des Projekts: `node .claude/verify.js` aus dem Repo-Wurzelverzeichnis.
// Baut alle Targets (DuckingCore, App) und führt die Tests aus. exit 0 = grün.
// Parallelität höchstens 80 % der Kerne (Ressourcen-Deckel).
// Die Tests brauchen weder Audiogerät noch Anruf; nichts hier spielt Ton ab.
const { spawnSync } = require("child_process");
const os = require("os");
const path = require("path");

const root = path.resolve(__dirname, "..");
const jobs = String(Math.max(1, Math.floor(os.cpus().length * 0.8)));

function step(cmd, args, env = {}) {
  console.log(`> ${cmd} ${args.join(" ")}`);
  const r = spawnSync(cmd, args, { cwd: root, stdio: "inherit", env: { ...process.env, ...env } });
  if (r.error) {
    console.error(`verify: ${cmd} nicht startbar: ${r.error.message}`);
    process.exit(1);
  }
  if (r.status !== 0) {
    console.error(`verify: ROT – ${cmd} ${args[0]} endete mit ${r.status}`);
    process.exit(r.status || 1);
  }
}

step("swift", ["build", "--build-tests", "-j", jobs]);
step("swift", ["test", "--skip-build", "--parallel", "--num-workers", jobs]);
// App-Bundle (Release-Build, Info.plist, ad-hoc-Signatur prüfen); in quick ausgelassen. Baut nach .build,
// damit ein signiertes dist/unduck.app erhalten bleibt; Signier-Variablen aus der Shell gelten hier nicht.
if (process.env.VERIFY_LEVEL !== "quick")
  step("tools/make-app.sh", [], { UNDUCK_APP_DIR: path.join(root, ".build", "verify-app"),
                                  UNDUCK_SIGN_IDENTITY: "", UNDUCK_NOTARY_PROFILE: "" });
console.log("verify: grün");
