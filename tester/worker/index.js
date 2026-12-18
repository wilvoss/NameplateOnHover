// NOH tester update server.
//
// Every request needs a tester key in the X-NOH-Key header. TESTER_KEYS (a secret) is a JSON object
// of key -> tester name. Served from the BUILDS bucket:
//   GET /latest.json   the newest tester build: { version, build, file, sha256, size, published }
//   GET /latest.txt    the same as key=value lines, for the Mac updater (no JSON parser in bash)
//   GET /builds/<zip>  a build
// Anything else is a 404; a missing or unknown key is a 401.

const BUILD_FILE = /^\/builds\/[A-Za-z0-9._-]+\.zip$/;
const TYPES = { json: "application/json", txt: "text/plain; charset=utf-8", zip: "application/zip" };

function reply(status, text) {
  return new Response(text + "\n", {
    status,
    headers: { "content-type": TYPES.txt, "cache-control": "no-store" },
  });
}

function testerFor(env, key) {
  if (!key) return null;
  let keys;
  try {
    keys = JSON.parse(env.TESTER_KEYS || "{}");
  } catch {
    return null;
  }
  return Object.prototype.hasOwnProperty.call(keys, key) ? String(keys[key]) : null;
}

export default {
  async fetch(request, env) {
    if (request.method !== "GET" && request.method !== "HEAD") return reply(405, "Method not allowed");
    const tester = testerFor(env, request.headers.get("X-NOH-Key"));
    if (!tester) return reply(401, "Unknown tester key");

    const path = new URL(request.url).pathname;
    if (path !== "/latest.json" && path !== "/latest.txt" && !BUILD_FILE.test(path)) {
      return reply(404, "Not found");
    }
    const object = await env.BUILDS.get(path.slice(1));
    if (!object) return reply(404, "Not found");

    console.log(JSON.stringify({ tester, path, agent: request.headers.get("user-agent") }));
    const extension = path.split(".").pop();
    return new Response(request.method === "HEAD" ? null : object.body, {
      headers: {
        "content-type": TYPES[extension] || "application/octet-stream",
        "content-length": String(object.size),
        "cache-control": "no-store",
        etag: object.httpEtag,
      },
    });
  },
};
