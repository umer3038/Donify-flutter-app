# Free-text reader proxy

This small Cloudflare Worker reads a donor's sentence with Gemini. The app
sends the text and gets a short item list back.

The Gemini key lives only in the Worker. It is a secret and never part of the
Flutter build, so a copied app cannot leak it.

The Worker runs on the free Cloudflare plan and the Gemini free tier. You need
no bank card.

## What it does

```
POST /parse   {"text": "20 kg of rice and 5 gently used blankets"}
200           {"items":[{"title":"Rice","category":"food","quantity":20,"unit":"kg"}]}
```

- It accepts text from 3 to 600 characters.
- It returns at most 5 items.
- It drops any item with an unknown category or no title.
- It allows browser calls (CORS), because the web app is a browser app.
- If the model or the network fails, it answers with an error. The app then
  reads the text with its own word list, so the donor can still post.

## Setup, step by step

1. Make a free Gemini API key at <https://aistudio.google.com/apikey>.
   The free tier needs no card.
2. Install the Worker tool and sign in:
   ```bash
   cd worker/gemini-parse
   npm install
   npx wrangler login
   ```
3. Deploy once. The output shows the URL, for example
   `https://donify-parse.your-name.workers.dev`. On the first deploy the tool
   asks you to pick a `workers.dev` name:
   ```bash
   npx wrangler deploy
   ```
   The Worker answers errors until it has a key. That is expected.
4. Store the key as a secret. Paste the key when the tool asks. This command
   also deploys the new version:
   ```bash
   npx wrangler secret put GEMINI_API_KEY
   ```
5. Build the app with that URL plus `/parse`:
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
| `GEMINI_API_KEY` | secret | the Gemini key; never put it in `wrangler.toml` |
| `GEMINI_MODEL` | `wrangler.toml` | model name, default `gemini-3.5-flash-lite` (free tier) |
| `ALLOWED_ORIGIN` | `wrangler.toml` | set to `https://donify-c35ab.web.app` to serve only your app |

Change a variable, then run `npx wrangler deploy` again.

## Troubleshooting a 502 answer

The Worker forwards Gemini's HTTP status in `upstreamStatus` on a failure and
logs the upstream reason in `wrangler tail`.

- **401 (`API key not valid`)** — the stored secret was rejected before the
  request reached a model. Create a fresh key at
  <https://aistudio.google.com/apikey> (in a new AI Studio project if needed),
  then store it again. Paste it without quotes or line breaks:

  ```bash
  npx wrangler secret put GEMINI_API_KEY
  ```

  Test the key directly with the same header the Worker uses:

  ```bash
  curl "https://generativelanguage.googleapis.com/v1beta/models" \
    -H "x-goog-api-key: YOUR_API_KEY"
  ```

- **404** — the model name in `GEMINI_MODEL` does not exist for this key.
  Change it in `wrangler.toml` and deploy again.

Until the Worker answers `200`, the app falls back to its built-in word list;
donors can still post donations.

## Limits and costs

- Free Cloudflare Workers allow 100,000 requests per day.
- The Gemini free tier has its own daily limit per model. When it is used up,
  the Worker returns an error and the app falls back to the word list.
- The key is server side, but this is not a login. Anyone with the Worker URL
  can send text. Set `ALLOWED_ORIGIN` and watch your free quota. If the URL
  leaks, rotate the key in AI Studio and store it again with
  `wrangler secret put GEMINI_API_KEY`.
- The donor's sentence leaves the phone only when the AI reader is on. The app
  says so under the text box.
- Google states that free-tier prompts may be used to improve its products.
  Do not send private data.
