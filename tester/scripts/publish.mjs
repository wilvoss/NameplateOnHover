// npm run publish:tester: builds a tester build from the add-on folder as it is now and uploads
// it. The zip goes up first and the manifests last, so an updater never sees a manifest whose zip
// isn't there yet. Every build stays in the bucket; updaters only ever fetch the latest.
import path from "node:path";
import { BUCKET, wrangler } from "./lib.mjs";
import { buildTester } from "./build.mjs";

try {
  const { out, manifest, dirty } = buildTester();
  if (dirty) {
    console.warn("Note: the add-on folder has uncommitted changes; they're in this build.");
  }
  const put = (key, type) =>
    wrangler(["r2", "object", "put", `${BUCKET}/${key}`, "--file", path.join(out, key), "--content-type", type, "--remote"]);
  put(manifest.file, "application/zip");
  put("latest.json", "application/json");
  put("latest.txt", "text/plain; charset=utf-8");
  console.log(`\nPublished tester build ${manifest.build} (v${manifest.version}, ${manifest.commit}).`);
  console.log("Testers' updaters pick it up within the hour; it takes effect on their next /reload.");
} catch (error) {
  console.error(error.message);
  process.exit(1);
}
