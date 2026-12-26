# Free-text reader proxy

This small Cloudflare Worker reads a donor's sentence into a short item list
for the app.

It has two readers:

1. **Gemini** when a `GEMINI_API_KEY` secret is stored. The key lives only in
   the Worker and is never part of the Flutter build.
2. **Workers AI** as a keyless backup using this Cloudflare account's free
   allowance (`[ai] binding = "AI"` in `wrangler.toml`). It answers whenever
   Gemini is missing, rejects the key, or fails.

The Worker runs on the free Cloudflare plan. You need no bank card.

## What it does

```
POST /parse   {"text": "20 kg of rice and 5 gently used blankets"}
200           {"items":[{"title":"Rice","category":"food","quantity":20,"unit":"kg"}],"provider":"workers-ai"}
```

- It accepts text from 3 to 600 characters.
- It returns at most 5 items and says which reader answered in `provider`.
- It drops any item with an unknown category or no title.
- It allows browser calls (CORS), because the web app is a browser app.
- If both readers fail, it answers with a 502 error. The app then reads the
  text with its own word list, so the donor can still post.

## Setup, step by step

1. Install the Worker tool and sign in:
   ```bash
   cd worker/gemini-parse
   npm install
   npx wrangler login
   ```
2. Deploy. The output shows the URL, for example
   `https://donify-parse.your-name.workers.dev`. On the first deploy the tool
   asks you to pick a `workers.dev` name:
   ```bash
   npx wrangler deploy
   ```
   The deployed Worker already reads text through Workers AI, because the `AI`
   binding is declared in `wrangler.toml`.
3. Optional: add Gemini as the primary reader. Make a free key at
   <https://aistudio.google.com/apikey> and store it as a secret:
   ```bash
   npx wrangler secret put GEMINI_API_KEY
   ```
   The Worker skips Gemini when no key is stored. If a stored key stops working,
   the Worker logs the failure and Workers AI answers instead.
4. Build the app with that URL plus `/parse`:
   ```bash
   cd ../..
   flutter build web --release \
     --dart-define=DONIFY_AI_URL=https://donify-parse.your-name.workers.dev/parse
   ```

Without `DONIFY_AI_URL` the app still reads text, but only with the built-in
word list on the device.

## Test it by hand

```bash
curl -X POST https://donify-parse.your-name.workers.dev/parse \
  -H 'Content-Type: application/json' \
  -d '{"text":"10 kg of rice and 4 gently used jackets"}'
```

## Settings

| Name | Where | Meaning |
| --- | --- | --- |
| `GEMINI_API_KEY` | secret | optional Gemini key; never put it in `wrangler.toml` |
| `GEMINI_MODEL` | `wrangler.toml` | Gemini model, default `gemini-3.5-flash-lite` |
| `WORKERS_AI_MODEL` | `wrangler.toml` | backup model, default `@cf/meta/llama-3.3-70b-instruct-fp8-fast` |
| `ALLOWED_ORIGIN` | `wrangler.toml` | set to `https://donify-c35ab.web.app` to serve only your app |
| `[ai] binding = "AI"` | `wrangler.toml` | enables the keyless Workers AI backup reader |

Change a variable, then run `npx wrangler deploy` again.

## Troubleshooting a 502 answer

Run `npx wrangler tail` while testing, then look for these lines:

- **`Gemini answered 401` / `403`** — the stored key was rejected. The Worker
  already falls through to Workers AI, so requests still answer `200`. Replace
  the key with a fresh one from <https://aistudio.google.com/apikey> when you
  want Gemini back:

  ```bash
  npx wrangler secret put GEMINI_API_KEY
  ```

  To remove an invalid key entirely:

  ```bash
  npx wrangler secret delete GEMINI_API_KEY
  ```

- **`Gemini answered 404`** — the model name in `GEMINI_MODEL` does not exist
  for this key. Change it in `wrangler.toml` and deploy again.
- **`Workers AI failed`** — the backup model name is missing, deprecated, or
  the daily free allowance is used up. Pick a current text model from
  <https://developers.cloudflare.com/workers-ai/models/>, set
  `WORKERS_AI_MODEL`, and deploy again. A deprecated model name is logged as
  `Was deprecated...`; Workers AI removes old models over time.

Until the Worker answers `200`, the app falls back to its built-in word list;
donors can still post donations.

## Limits and costs

- Free Cloudflare Workers allow 100,000 requests per day.
- Workers AI has its own daily free allowance. When it is used up, both readers
  fail and the app falls back to the word list.
- Gemini has a daily free quota per model. When it is used up, the Worker falls
  through to Workers AI if that allowance is still available.
- The key is server side, but this is not a login. Anyone with the Worker URL
  can send text. Set `ALLOWED_ORIGIN` and watch your free quota. If the URL
  leaks, rotate the key in AI Studio and store it again with
  `wrangler secret put GEMINI_API_KEY`.
- The donor's sentence leaves the phone only when the AI reader is on. The app
  says so under the text box.
- Google states that free-tier Gemini prompts may be used to improve its
  products. Do not send private data.
