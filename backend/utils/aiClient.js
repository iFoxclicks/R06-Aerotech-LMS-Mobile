// utils/aiClient.js
// One small client for the assignment analysis. Uses Claude when ANTHROPIC_API_KEY
// is set, otherwise falls back to the Groq key the project already has.
//   ANTHROPIC_API_KEY, ANTHROPIC_MODEL (default claude-sonnet-5-5)
//   GROQ_API_KEY, GROQ_VISION_MODEL (default meta-llama/llama-4-scout-17b-16e-instruct),
//   GROQ_TEXT_MODEL (default openai/gpt-oss-120b)
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export function aiProvider() {
  if (process.env.ANTHROPIC_API_KEY) return "anthropic";
  if (process.env.GROQ_API_KEY) return "groq";
  return null;
}

export function parseJsonLoose(text) {
  const t = String(text || "").replace(/```json|```/gi, "").trim();
  const a = t.indexOf("{");
  const b = t.lastIndexOf("}");
  if (a === -1 || b <= a) throw new Error("AI reply did not contain JSON");
  return JSON.parse(t.slice(a, b + 1));
}

async function post(url, headers, body, tries = 4) {
  let last;
  for (let i = 0; i < tries; i++) {
    try {
      const res = await fetch(url, { method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(body) });
      if (res.ok) return await res.json();
      const msg = await res.text();
      last = new Error(`AI request failed (${res.status}): ${msg.slice(0, 300)}`);
      if (![408, 429, 500, 502, 503, 529].includes(res.status)) throw last;
      const wait = Number(res.headers.get("retry-after")) * 1000 || 2000 * 2 ** i;
      await sleep(Math.min(wait, 20000));
    } catch (err) {
      last = err;
      if (/AI request failed \((4\d\d)\)/.test(err.message) && !/\(429\)|\(408\)/.test(err.message)) throw err;
      if (i < tries - 1) await sleep(2000 * 2 ** i);
    }
  }
  throw last;
}

// images: [{ mediaType: "image/jpeg", base64 }]  -> parsed JSON object
export async function askJson({ system, prompt, images = [], maxTokens = 4096 }) {
  const provider = aiProvider();
  if (!provider) throw new Error("No AI key configured. Set ANTHROPIC_API_KEY or GROQ_API_KEY in the backend .env");

  if (provider === "anthropic") {
    const data = await post(
      "https://api.anthropic.com/v1/messages",
      { "x-api-key": process.env.ANTHROPIC_API_KEY, "anthropic-version": "2023-06-01" },
      {
        model: process.env.ANTHROPIC_MODEL || "claude-sonnet-5-5",
        max_tokens: maxTokens,
        system,
        messages: [
          {
            role: "user",
            content: [
              ...images.map((im) => ({ type: "image", source: { type: "base64", media_type: im.mediaType, data: im.base64 } })),
              { type: "text", text: prompt },
            ],
          },
        ],
      }
    );
    return parseJsonLoose((data.content || []).filter((c) => c.type === "text").map((c) => c.text).join("\n"));
  }

  const model = images.length
  ? process.env.GROQ_VISION_MODEL || "qwen/qwen3.8-27b"
    : process.env.GROQ_TEXT_MODEL || "openai/gpt-oss-120b";
  const data = await post(
    "https://api.groq.com/openai/v1/chat/completions",
    { Authorization: `Bearer ${process.env.GROQ_API_KEY}` },
    {
      model,
      temperature: 0,
      max_tokens: maxTokens,
      messages: [
        { role: "system", content: system },
        {
          role: "user",
          content: images.length
            ? [
                ...images.map((im) => ({ type: "image_url", image_url: { url: `data:${im.mediaType};base64,${im.base64}` } })),
                { type: "text", text: prompt },
              ]
            : prompt,
        },
      ],
    }
  );
  return parseJsonLoose(data.choices?.[0]?.message?.content);
}
