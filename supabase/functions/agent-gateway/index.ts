const maxBodyBytes = 64 * 1024;
const maxReplyBytes = 256 * 1024;
const windowMs = 60_000;
const maxCallsPerWindow = 30;
const calls = new Map<string, { count: number; until: number }>();

function reply(status: number, body: unknown, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      ...headers,
    },
  });
}

function object(value: unknown): Record<string, unknown> | undefined {
  if (value && typeof value === "object" && !Array.isArray(value)) {
    return value as Record<string, unknown>;
  }
}

async function readJson(body: ReadableStream<Uint8Array> | null, limit: number) {
  if (!body) throw new TypeError("Missing body");
  const reader = body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let text = "";
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) return JSON.parse(text + decoder.decode()) as unknown;
      size += value.byteLength;
      if (size > limit) throw new RangeError("Body exceeds limit");
      text += decoder.decode(value, { stream: true });
    }
  } finally {
    await reader.cancel();
  }
}

function authorizeRate(owner: string) {
  const now = Date.now();
  const existing = calls.get(owner);
  if (existing && existing.until > now) {
    if (existing.count >= maxCallsPerWindow) return false;
    existing.count++;
    return true;
  }
  if (calls.size >= 1024) {
    for (const [key, entry] of calls) {
      if (entry.until <= now) calls.delete(key);
    }
    if (calls.size >= 1024) return false;
  }
  calls.set(owner, { count: 1, until: now + windowMs });
  return true;
}

async function dispatch(request: Request): Promise<Response> {
  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/i.test(authorization)) {
    return reply(401, { error: "unauthorized" });
  }
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !key) return reply(503, { error: "auth_unavailable" });

  let user: Record<string, unknown> | undefined;
  try {
    const auth = await fetch(`${base.replace(/\/+$/, "")}/auth/v1/user`, {
      headers: { authorization, apikey: key },
      redirect: "error",
      signal: AbortSignal.timeout(5_000),
    });
    if ([400, 401, 403].includes(auth.status)) {
      await auth.body?.cancel();
      return reply(401, { error: "unauthorized" });
    }
    if (!auth.ok) {
      await auth.body?.cancel();
      return reply(503, { error: "auth_unavailable" });
    }
    user = object(await readJson(auth.body, maxReplyBytes));
  } catch {
    return reply(503, { error: "auth_unavailable" });
  }
  if (typeof user?.id !== "string" || !user.id || user.is_anonymous === true) {
    return reply(401, { error: "unauthorized" });
  }

  if (request.method === "GET" && new URL(request.url).pathname.endsWith("/health")) {
    return reply(200, { status: "ok" });
  }
  if (request.method !== "POST") {
    return reply(405, { error: "method_not_allowed" }, { allow: "GET, POST" });
  }
  if (!authorizeRate(user.id)) {
    return reply(429, { error: "rate_limited" }, { "retry-after": "60" });
  }

  let body: Record<string, unknown> | undefined;
  try {
    body = object(await readJson(request.body, maxBodyBytes));
  } catch (error) {
    if (error instanceof RangeError) return reply(413, { error: "body_too_large" });
    return reply(400, { error: "invalid_request" });
  }
  if (!body) return reply(400, { error: "invalid_request" });
  if (body.action === "health") return reply(200, { status: "ok" });

  let prefix: string;
  let payload: Record<string, unknown>;
  switch (body.action) {
    case "chat_proxy":
      if (typeof body.prompt !== "string" || !body.prompt.trim()) {
        return reply(400, { error: "invalid_request" });
      }
      prefix = "AGENT_CHAT_PROXY";
      payload = { owner_id: user.id, prompt: body.prompt };
      break;
    case "connector_proxy":
      if (typeof body.connector_id !== "string" || !body.connector_id.trim() ||
          typeof body.query !== "string" || !body.query.trim()) {
        return reply(400, { error: "invalid_request" });
      }
      prefix = "AGENT_CONNECTOR_PROXY";
      payload = {
        owner_id: user.id,
        action: "search",
        connector_id: body.connector_id,
        query: body.query,
      };
      break;
    default:
      return reply(400, { error: "unsupported_action" });
  }

  const endpoint = Deno.env.get(`${prefix}_URL`);
  const credential = Deno.env.get(`${prefix}_TOKEN`);
  if (!endpoint || !credential) return reply(503, { error: "action_unavailable" });
  try {
    const upstream = new URL(endpoint);
    if (upstream.protocol !== "https:" || upstream.username || upstream.password) {
      return reply(503, { error: "action_unavailable" });
    }
    const response = await fetch(upstream, {
      method: "POST",
      headers: {
        authorization: `Bearer ${credential}`,
        "content-type": "application/json",
      },
      body: JSON.stringify(payload),
      redirect: "error",
      signal: AbortSignal.timeout(20_000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      if (response.status === 403) return reply(403, { error: "access_denied" });
      if (response.status === 429) return reply(429, { error: "rate_limited" });
      return reply(502, { error: "upstream_failed" });
    }
    const result = object(await readJson(response.body, maxReplyBytes));
    if (!result || !Object.hasOwn(result, "result")) {
      return reply(502, { error: "invalid_upstream_response" });
    }
    return reply(200, { result: result.result });
  } catch {
    return reply(502, { error: "upstream_failed" });
  }
}

Deno.serve(dispatch);
