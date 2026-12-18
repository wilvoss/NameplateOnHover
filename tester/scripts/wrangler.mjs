// Runs wrangler with the Cloudflare token loaded (see lib.mjs): node scripts/wrangler.mjs <args>
import { wrangler } from "./lib.mjs";

try {
  wrangler(process.argv.slice(2));
} catch (error) {
  console.error(error.message);
  process.exit(1);
}
