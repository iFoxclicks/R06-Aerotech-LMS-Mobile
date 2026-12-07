import fetch from "node-fetch";

const GROQ_MODEL = "openai/gpt-oss-120b";
const BATCH_SIZE = 3; // small enough to stay well under the 8000 TPM free-tier limit
const DELAY_BETWEEN_BATCHES_MS = 2500;
const MAX_RETRIES_PER_BATCH = 3;
const RETRY_BACKOFF_MS = [2000, 5000, 10000]; // widening pause between retries


function sleep(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

// Retries a single batch up to MAX_RETRIES_PER_BATCH times with backoff.
// Only after every retry is exhausted does the caller fall back to nulls
// for that batch — a question is never silently zeroed on the first
// transient failure (rate limit, network blip, malformed JSON reply).
async function scoreOneBatchWithRetry(chunk) {
  let lastErr;
  for (let attempt = 0; attempt <= MAX_RETRIES_PER_BATCH; attempt++) {
    try {
      return await scoreOneBatch(chunk);
    } catch (err) {
      lastErr = err;
      if (attempt < MAX_RETRIES_PER_BATCH) {
        const backoff = RETRY_BACKOFF_MS[attempt] ?? 10000;
        console.warn(`SCORE WITH LLM — batch attempt ${attempt + 1} failed (${err.message}), retrying in ${backoff}ms`);
        await sleep(backoff);
      }
    }
  }
  console.error("SCORE WITH LLM — batch failed after all retries:", lastErr.message);
  throw lastErr;
}
  
  async function scoreOneBatch(items) {
    const GROQ_API_KEY = process.env.GROQ_API_KEY;
  
    const payload = items.map((i, idx) => ({
      index: idx,
      questionId: i.questionId,
      question: i.prompt,
      maxMarks: i.marks,
      modelAnswer: i.modelAnswer || "(no model answer available — grade on general correctness)",
      studentAnswer: i.studentAnswer || "(no answer given)",
    }));
  
    const systemPrompt = `You are grading student exam answers. For each item, compare the student's answer to the model answer's KEY IDEAS — not exact wording. Award partial credit for partially correct answers. Return ONLY a JSON array, no prose, no markdown fences, matching this shape exactly:
  [{"index": 0, "marksAwarded": <number, 0 to maxMarks, can be fractional>, "confidence": <0 to 1>, "reasoning": "<one short sentence>"}]`;
  
    const res = await fetch("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${GROQ_API_KEY}`,
      },
      body: JSON.stringify({
        model: GROQ_MODEL,
        temperature: 0.1,
        messages: [
          { role: "system", content: systemPrompt },
          { role: "user", content: JSON.stringify(payload) },
        ],
      }),
    });
  
    if (!res.ok) {
      const body = await res.text();
      console.error("Groq API non-OK response:", res.status, body);
      throw new Error(`Groq API error: ${res.status}`);
    }
  
    const data = await res.json();
    const raw = data.choices?.[0]?.message?.content?.trim() || "[]";
    const cleaned = raw.replace(/^```json\s*|\s*```$/g, "");
    const results = JSON.parse(cleaned);

    // Treat a partial response (fewer scored items than questions sent)
    // as a failure so the retry wrapper re-tries the whole batch instead
    // of silently letting one question fall through as null.
    const missingIndices = payload.filter((p) => !results.some((r) => r.index === p.index));
    if (missingIndices.length > 0) {
      throw new Error(`Groq response missing ${missingIndices.length} of ${payload.length} items in this batch`);
    }

    return payload.map((p) => {
      const r = results.find((x) => x.index === p.index);
      return {
        questionId: p.questionId,
        marksAwarded: Math.max(0, Math.min(p.maxMarks, r.marksAwarded)),
        confidence: r?.confidence ?? null,
        reasoning: r?.reasoning ?? null,
      };
    });
  }
  

  export async function scoreWrittenAnswersWithLLM(items) {
    const GROQ_API_KEY = process.env.GROQ_API_KEY;
  
    if (!GROQ_API_KEY || items.length === 0) {
      console.warn("scoreWrittenAnswersWithLLM — skipping LLM call. Key present:", !!GROQ_API_KEY, "items:", items.length);
      return items.map((i) => ({ questionId: i.questionId, marksAwarded: null, confidence: null, reasoning: null }));
    }
  
    const allResults = [];
  
    for (let i = 0; i < items.length; i += BATCH_SIZE) {
        const chunk = items.slice(i, i + BATCH_SIZE);
        try {
          const chunkResults = await scoreOneBatchWithRetry(chunk);
          allResults.push(...chunkResults);
        } catch (err) {
          // Every retry exhausted — this batch genuinely could not be
          // scored. Fall back to null (teacher grades manually) rather
          // than blocking the whole submission.
          allResults.push(...chunk.map((i) => ({ questionId: i.questionId, marksAwarded: null, confidence: null, reasoning: null })));
        }
  
      // Pause between batches so we don't blow the per-minute token limit,
      // but skip the wait after the very last batch.
      if (i + BATCH_SIZE < items.length) {
        await sleep(DELAY_BETWEEN_BATCHES_MS);
      }
    }
  
    return allResults;
  }