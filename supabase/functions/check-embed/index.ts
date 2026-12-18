// Checks whether a web page allows itself to be shown inside a frame.
// Called by the display tablet before it shows a "website" post.
// Returns only { embeddable: true | false }. It never returns the page itself.
//
// Deploy (no JWT check, because the app uses the publishable key):
//   supabase functions deploy check-embed --no-verify-jwt

const ALLOWED_ORIGIN = "https://bd12930.github.io"; // where the display runs
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, authorization, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

// Local and private addresses are refused so this function cannot be used to probe internal hosts.
const BLOCKED_HOST = /^(localhost|.*\.local|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|0\.|\[?::1\]?|\[?f[cd])/i;

function json(body: unknown): Response {
  return new Response(JSON.stringify(body), {
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

// Decide from the response headers whether a browser will show the page inside a frame on our origin.
function allowsFraming(headers: Headers): boolean {
  const csp = (headers.get("content-security-policy") || "").toLowerCase();
  const fa = csp.match(/frame-ancestors\s+([^;]+)/);
  if (fa) {
    const sources = fa[1].trim().split(/\s+/);
    return sources.some((s) => s === "*" || s === "https:" || s === ALLOWED_ORIGIN);
  }
  const xfo = (headers.get("x-frame-options") || "").toLowerCase().trim();
  if (xfo === "") return true;
  // DENY and SAMEORIGIN both refuse us. ALLOW-FROM is ignored by current browsers, so treat it as a refusal too.
  return false;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "GET") return json({ embeddable: false, reason: "method" });

  const raw = new URL(req.url).searchParams.get("url") || "";
  let target: URL;
  try {
    target = new URL(raw);
  } catch {
    return json({ embeddable: false, reason: "bad-url" });
  }
  if (!/^https?:$/.test(target.protocol) || BLOCKED_HOST.test(target.hostname)) {
    return json({ embeddable: false, reason: "not-allowed" });
  }

  try {
    const res = await fetch(target, {
      method: "GET",
      redirect: "follow",
      signal: AbortSignal.timeout(8000),
      headers: { "User-Agent": "Mozilla/5.0 (compatible; WhiteboardCheck/1.0)" },
    });
    await res.body?.cancel();
    return json({ embeddable: allowsFraming(res.headers) });
  } catch {
    return json({ embeddable: false, reason: "unreachable" });
  }
});
