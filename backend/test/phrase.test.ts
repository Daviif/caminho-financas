import { test } from "node:test";
import assert from "node:assert/strict";
import { handle } from "../src/index.ts";
import { extractJson, validateParsed, validateRequest } from "../src/phrase.ts";

const cards = [{ id: "c1", name: "Cartão Azul" }, { id: "c2", name: "Cartão Roxo" }];
const req = { text: "20 café no cartão azul", cards, today: "2026-03-01" };

const post = (body: unknown, headers: Record<string, string> = {}) =>
  new Request("https://x/", { method: "POST", body: JSON.stringify(body), headers });

const fakeClaude = (text: string, status = 200) =>
  (async () => new Response(JSON.stringify({ content: [{ type: "text", text }] }), { status })) as typeof fetch;

test("validateRequest rejeita entradas ruins", () => {
  assert.equal(validateRequest(null), null);
  assert.equal(validateRequest({ ...req, text: "" }), null);
  assert.equal(validateRequest({ ...req, text: "x".repeat(301) }), null);
  assert.equal(validateRequest({ ...req, today: "ontem" }), null);
  assert.equal(validateRequest({ ...req, cards: [{ id: 1 }] }), null);
  assert.ok(validateRequest(req));
});

test("validateParsed aceita resposta válida", () => {
  const r = validateParsed({ type: "out", amountCents: 2000, cat: "Alimentação", pay: "c1", date: "2026-03-01", desc: "Café" }, req);
  assert.deepEqual(r, { type: "out", amountCents: 2000, cat: "Alimentação", pay: "c1", date: "2026-03-01", desc: "Café", installments: 1 });
});

test("installments: opcional, só no cartão, de 1 a 24", () => {
  const ok = { type: "out", amountCents: 60000, cat: "Compras online", pay: "c1", date: "2026-03-01", desc: "Notebook" };
  assert.equal(validateParsed(ok, req)?.installments, 1);
  assert.equal(validateParsed({ ...ok, installments: 3 }, req)?.installments, 3);
  assert.equal(validateParsed({ ...ok, pay: "acc", installments: 3 }, req)?.installments, 1);
  assert.equal(validateParsed({ ...ok, installments: 0 }, req), null);
  assert.equal(validateParsed({ ...ok, installments: 25 }, req), null);
  assert.equal(validateParsed({ ...ok, installments: 2.5 }, req), null);
  assert.equal(validateParsed({ ...ok, installments: "3" }, req), null);
});

test("validateParsed rejeita categoria inventada, valor não inteiro, cartão inexistente", () => {
  const ok = { type: "out", amountCents: 2000, cat: "Alimentação", pay: "c1", date: "2026-03-01", desc: "x" };
  assert.equal(validateParsed({ ...ok, cat: "Comida" }, req), null);
  assert.equal(validateParsed({ ...ok, amountCents: 20.5 }, req), null);
  assert.equal(validateParsed({ ...ok, amountCents: 0 }, req), null);
  assert.equal(validateParsed({ ...ok, pay: "c9" }, req), null);
  assert.equal(validateParsed({ ...ok, type: "out", cat: "Salário" }, req), null);
});

test("entrada é sempre na conta", () => {
  const r = validateParsed({ type: "in", amountCents: 300000, cat: "Salário", pay: "c1", date: "2026-03-01", desc: "" }, req);
  assert.equal(r?.pay, "acc");
  assert.equal(r?.desc, "Salário");
});

test("extractJson tolera cerca de markdown", () => {
  assert.deepEqual(extractJson('```json\n{"a":1}\n```'), { a: 1 });
  assert.equal(extractJson("sem json"), null);
});

test("handle: caminho feliz", async () => {
  const out = '{"type":"out","amountCents":2000,"cat":"Alimentação","pay":"c1","date":"2026-03-01","desc":"Café"}';
  const res = await handle(post(req), { ANTHROPIC_API_KEY: "k" }, fakeClaude(out));
  assert.equal(res.status, 200);
  assert.equal((await res.json() as { cat: string }).cat, "Alimentação");
});

test("handle: token do app é exigido quando configurado", async () => {
  const env = { ANTHROPIC_API_KEY: "k", APP_TOKEN: "t" };
  assert.equal((await handle(post(req), env, fakeClaude("{}"))).status, 401);
  const out = '{"type":"out","amountCents":1,"cat":"Outros","pay":"acc","date":"2026-03-01","desc":"x"}';
  const ok = await handle(post(req, { authorization: "Bearer t" }), env, fakeClaude(out));
  assert.equal(ok.status, 200);
});

test("handle: erros do upstream e saída inválida viram 502/422; chave nunca vaza", async () => {
  const env = { ANTHROPIC_API_KEY: "SEGREDO" };
  assert.equal((await handle(post(req), env, fakeClaude("", 500))).status, 502);
  const bad = await handle(post(req), env, fakeClaude("não sei"));
  assert.equal(bad.status, 422);
  assert.ok(!(await bad.text()).includes("SEGREDO"));
  assert.equal((await handle(new Request("https://x/", { method: "GET" }), env)).status, 405);
  assert.equal((await handle(post({ nope: 1 }), env)).status, 400);
});

test("handle: envia a chave só no header para a Anthropic", async () => {
  let seen: RequestInit | undefined;
  const f = (async (_u: string, init?: RequestInit) => {
    seen = init;
    return new Response(JSON.stringify({ content: [{ type: "text", text: "{}" }] }));
  }) as unknown as typeof fetch;
  await handle(post(req), { ANTHROPIC_API_KEY: "k123" }, f);
  assert.equal((seen!.headers as Record<string, string>)["x-api-key"], "k123");
  assert.ok(!String(seen!.body).includes("k123"));
});

test("handle: pede ao modelo esforço baixo, com folga de tokens e sem parâmetros removidos", async () => {
  let sent: Record<string, unknown> = {};
  const f = (async (_u: string, init?: RequestInit) => {
    sent = JSON.parse(String(init!.body));
    return new Response(JSON.stringify({ content: [{ type: "text", text: "{}" }] }));
  }) as unknown as typeof fetch;
  await handle(post(req), { ANTHROPIC_API_KEY: "k" }, f);
  assert.equal(sent.model, "claude-haiku-5-5");
  assert.deepEqual(sent.output_config, { effort: "low" });
  assert.ok((sent.max_tokens as number) >= 1024);
  // Haiku 5.5 recusa temperature/top_p/top_k diferentes do padrão e prefill.
  for (const k of ["temperature", "top_p", "top_k"]) assert.ok(!(k in sent));
  const msgs = sent.messages as { role: string }[];
  assert.equal(msgs[msgs.length - 1].role, "user");
});
