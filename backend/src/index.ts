import { buildSystemPrompt, extractJson, validateParsed, validateRequest } from "./phrase.ts";

interface Env {
  ANTHROPIC_API_KEY: string;
  APP_TOKEN?: string;
  MODEL?: string;
}

const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json" } });

export async function handle(request: Request, env: Env, fetchFn: typeof fetch = fetch): Promise<Response> {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (env.APP_TOKEN && request.headers.get("authorization") !== `Bearer ${env.APP_TOKEN}`) {
    return json({ error: "unauthorized" }, 401);
  }
  let body: unknown;
  try { body = await request.json(); } catch { return json({ error: "bad_json" }, 400); }
  const req = validateRequest(body);
  if (!req) return json({ error: "bad_request" }, 400);

  let upstream: Response;
  try {
    upstream = await fetchFn("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-api-key": env.ANTHROPIC_API_KEY,
        "anthropic-version": "2023-06-01",
      },
      body: JSON.stringify({
        model: env.MODEL ?? "claude-haiku-5-5",
        // Haiku 5.5 pensa por padrão e o raciocínio conta no max_tokens: effort
        // baixo mantém a resposta rápida e barata, e 1024 deixa folga para o JSON.
        max_tokens: 1024,
        output_config: { effort: "low" },
        system: buildSystemPrompt(req),
        messages: [{ role: "user", content: req.text }],
      }),
    });
  } catch {
    return json({ error: "upstream_unreachable" }, 502);
  }
  if (!upstream.ok) return json({ error: "upstream_error", status: upstream.status }, 502);

  const data = (await upstream.json()) as { content?: { type: string; text?: string }[] };
  const text = (data.content ?? []).filter((c) => c.type === "text").map((c) => c.text ?? "").join("");
  const parsed = validateParsed(extractJson(text), req);
  if (!parsed) return json({ error: "unparseable" }, 422);
  return json(parsed);
}

export default { fetch: (req: Request, env: Env) => handle(req, env) };
