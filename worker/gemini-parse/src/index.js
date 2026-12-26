// Donify free-text reader.
//
// The app sends one sentence and gets back a short list of items. The Gemini
// key stays here, inside Cloudflare, and is never part of the app build, so a
// copied app bundle cannot leak it.
//
// POST /parse  {"text": "20 kg of rice and 5 gently used blankets"}
// 200           {"items":[{"title":"Rice","category":"food",...}]}

const MAX_TEXT = 600;
const MAX_ITEMS = 5;

const CATEGORIES = [
  'food',
  'clothing',
  'essentials',
  'education',
  'hygiene',
  'medical',
];

const CONDITIONS = ['New', 'Good', 'Gently used', 'Fair'];

const PROMPT = `You read a donor's sentence for a donation app.
Return each physical item the donor offers as its own list entry.
Rules:
- Use only these categories: food, clothing, essentials, education, hygiene, medical.
- "title" is 1 to 4 words, in Title case, without the quantity, for example "Winter jackets".
- "quantity" is a whole number above zero. If the sentence gives no number, use 1.
- "unit" is the counting word, for example kg, boxes, bags, pairs, items. Use "items" when unsure.
- "condition" is one of New, Good, Gently used, Fair. Leave it out when the sentence does not say.
- Do not invent items. If the sentence names no item, return an empty list.
- At most ${MAX_ITEMS} items, most important first.`;

const SCHEMA = {
  type: 'OBJECT',
  properties: {
    items: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          title: { type: 'STRING' },
          category: { type: 'STRING', enum: CATEGORIES },
          quantity: { type: 'INTEGER' },
          unit: { type: 'STRING' },
          condition: { type: 'STRING', enum: CONDITIONS },
        },
        required: ['title', 'category', 'quantity', 'unit'],
      },
    },
  },
  required: ['items'],
};

function corsHeaders(env, request) {
  const allowed = env.ALLOWED_ORIGIN || '*';
  const origin = request.headers.get('Origin') || '';
  const allow = allowed === '*' || origin === allowed ? allowed : allowed;
  return {
    'Access-Control-Allow-Origin': allow,
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Access-Control-Max-Age': '86400',
    Vary: 'Origin',
  };
}

function json(body, status, headers) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, 'Content-Type': 'application/json' },
  });
}

function cleanItem(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const title = typeof raw.title === 'string' ? raw.title.trim() : '';
  const category = typeof raw.category === 'string' ? raw.category.trim().toLowerCase() : '';
  if (!title || !CATEGORIES.includes(category)) return null;
  const quantity = Number.isFinite(raw.quantity) ? Math.round(raw.quantity) : 1;
  const unit = typeof raw.unit === 'string' ? raw.unit.trim().slice(0, 20) : '';
  const item = {
    title: title.slice(0, 80),
    category,
    quantity: Math.min(Math.max(quantity, 1), 100000),
    unit: unit || 'items',
  };
  if (typeof raw.condition === 'string' && CONDITIONS.includes(raw.condition)) {
    item.condition = raw.condition;
  }
  return item;
}

export default {
  async fetch(request, env) {
    const cors = corsHeaders(env, request);
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: cors });
    }
    if (request.method !== 'POST') {
      return json({ error: 'Use POST.' }, 405, cors);
    }
    if (new URL(request.url).pathname !== '/parse') {
      return json({ error: 'Not found.' }, 404, cors);
    }
    const apiKey = String(env.GEMINI_API_KEY ?? '')
      .trim()
      .replace(/^["']|["']$/g, '');
    if (!apiKey) {
      return json({ error: 'The proxy has no key.' }, 500, cors);
    }

    let text = '';
    try {
      const body = await request.json();
      text = typeof body.text === 'string' ? body.text.trim() : '';
    } catch {
      return json({ error: 'Send JSON like {"text": "..."}.' }, 400, cors);
    }
    if (text.length < 3) {
      return json({ error: 'The text is too short.' }, 400, cors);
    }
    if (text.length > MAX_TEXT) {
      return json({ error: 'The text is too long.' }, 413, cors);
    }

    const model = env.GEMINI_MODEL || 'gemini-3.5-flash-lite';
    const endpoint =
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;

    let response;
    try {
      response = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: PROMPT }] },
          contents: [{ role: 'user', parts: [{ text }] }],
          generationConfig: {
            temperature: 0,
            responseMimeType: 'application/json',
            responseSchema: SCHEMA,
          },
        }),
      });
    } catch {
      return json({ error: 'The AI service could not be reached.' }, 502, cors);
    }

    if (!response.ok) {
      const detail = await response.text().catch(() => '');
      console.error(
        `Gemini answered ${response.status} for model ${model}: ` +
          detail.slice(0, 500),
      );
      return json(
        {
          error: 'The AI service answered with an error.',
          upstreamStatus: response.status,
        },
        502,
        cors,
      );
    }

    let parsed;
    try {
      const data = await response.json();
      const raw =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? '';
      parsed = JSON.parse(raw);
    } catch {
      return json({ error: 'The AI answer was not usable JSON.' }, 502, cors);
    }

    const items = Array.isArray(parsed.items)
      ? parsed.items.slice(0, MAX_ITEMS).map(cleanItem).filter(Boolean)
      : [];

    return json({ items }, 200, cors);
  },
};
