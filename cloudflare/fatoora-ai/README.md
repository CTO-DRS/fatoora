# fatoora-ai

Worker proxy over Workers AI (free tier). Bindings: `AI`, `DB` (D1, schema.sql), secret `APP_KEY`.
Vars (optional): `LIMIT_INSTALL` (default 10), `LIMIT_GLOBAL` (default 60).
Models: image `@cf/black-forest-labs/flux-2-klein-4b`, text `@cf/meta/llama-3.3-70b-instruct-fp8-fast`
(the earlier Qwen3 choice was deprecated by Cloudflare on 2026-11-20).
Test: `node --test`. Deploy: PUT the script via the Cloudflare API with the bindings above.
