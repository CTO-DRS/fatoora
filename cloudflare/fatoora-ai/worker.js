// fatoora-ai: وسيط مجاني بين تطبيق فاتورة و Cloudflare Workers AI.
// - POST /v1/studio : تحسين صورة المنتج (FLUX.2 klein 4B، تحرير صورة). الأوامر ثابتة هنا فقط.
// - POST /v1/suggest: اقتراح شعار/مميزات من اسم المنتج (نموذج نصي).
// المفتاح الحقيقي لا يغادر Cloudflare. الحدود اليومية في D1: لكل تثبيت ولكل الحساب.

const IMAGE_MODEL = '@cf/black-forest-labs/flux-2-klein-4b';
const TEXT_MODEL = '@cf/meta/llama-3.3-70b-instruct-fp8-fast';
const VISION_MODEL = '@cf/mistralai/mistral-small-3.1-24b-instruct';
const MAX_IMAGE_BYTES = 1_500_000;

const DESCRIBE_SYSTEM = `أنت مساعد كتالوج لمتجر تجزئة في الخليج. انظر إلى صورة المنتج وأجب بكائن JSON واحد فقط بلا شرح ولا markdown:
{"name":"...","category":"...","description":"..."}
- name: اسم المنتج بالعربية كما يكتبه تاجر خليجي في فاتورته: 2 إلى 5 كلمات، نوع المنتج أولاً ثم صفة بارزة (لون أو حجم أو مادة) فقط إن كانت واضحة في الصورة. مثال: "قارورة حافظة حرارة سوداء"، "حذاء رياضي أبيض"، "عسل سدر".
- category: تصنيف بكلمة أو كلمتين (مثل: قوارير، أحذية، عطور، أدوات مطبخ، إلكترونيات، حقائب، مواد غذائية).
- description: جملة عربية واحدة قصيرة (حتى 18 كلمة) تصف ما يُرى فقط. إن ظهرت عدة قطع فاذكر عددها وألوانها.
قاعدة تعدد القطع: إن ظهرت عدة قطع من النوع نفسه بألوان مختلفة فاسم المنتج هو النوع بصيغة الجمع بلا لون واحد (مثل: \"قوارير رياضية\") ولا تنسب لوناً واحداً للكل. لا تذكر اسم علامة تجارية في name إلا إن كانت الكلمة الوحيدة الواضحة على المنتج نفسه.
قواعد صارمة: لا تخترع علامة تجارية أو رقماً أو مقاساً أو مادة غير ظاهرة. إن ظهرت علامة تجارية مكتوبة بوضوح فاذكرها بحروفها. إن لم تتأكد فاذكر النوع العام فقط. لا تكتب غير JSON.`;


const PROMPTS = {
  scene:
    'Place these exact products on a luxurious dark navy podium with golden spotlights and soft gold bokeh, premium product advertisement photo. Keep the products, their shapes, colors and printed labels unchanged. No added text.',
  studio:
    'Professional e-commerce product photo of these exact same products: clean light studio background, soft even lighting, sharp focus, correct white balance, remove clutter and background objects. Keep every product, color and printed label exactly as in the input. No added text.',
};

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });

export function b64ToBytes(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export function cleanList(v, max, maxLen) {
  if (!Array.isArray(v)) return [];
  return v
    .filter((s) => typeof s === 'string')
    .map((s) => s.replace(/\s+/g, ' ').trim())
    .filter((s) => s.length > 0)
    .map((s) => s.slice(0, maxLen))
    .slice(0, max);
}

// يقتطع أول كائن JSON من رد النموذج (قد يحيط به نص أو علامات).
export function parseSuggestion(text) {
  let o;
  if (text && typeof text === 'object') {
    o = text; // بعض النماذج ترجع كائناً جاهزاً
  } else {
    const m = /\{[\s\S]*\}/.exec(String(text || ''));
    if (!m) return null;
    try {
      o = JSON.parse(m[0]);
    } catch {
      return null;
    }
  }
  const tagline = typeof o.tagline === 'string' ? o.tagline.replace(/\s+/g, ' ').trim().slice(0, 40) : '';
  const highlights = cleanList(o.highlights, 3, 24);
  const features = cleanList(o.features, 4, 32);
  if (!tagline && highlights.length === 0 && features.length === 0) return null;
  return { tagline, highlights, features };
}

// يزيد العداد بذرية ويرجع true إن بقي ضمن الحد.
export async function takeQuota(db, day, who, limit) {
  await db
    .prepare('INSERT INTO usage(day, who, n) VALUES(?1, ?2, 1) ON CONFLICT(day, who) DO UPDATE SET n = n + 1')
    .bind(day, who)
    .run();
  const row = await db.prepare('SELECT n FROM usage WHERE day = ?1 AND who = ?2').bind(day, who).first();
  return (row?.n ?? 0) <= limit;
}

async function guard(req, env, kind, perI, perG) {
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  if (!env.APP_KEY || req.headers.get('x-app-key') !== env.APP_KEY) return json({ error: 'auth' }, 401);
  const install = (req.headers.get('x-install') || '').trim();
  if (!/^[A-Za-z0-9_-]{8,64}$/.test(install)) return json({ error: 'install' }, 400);
  const day = new Date().toISOString().slice(0, 10);
  const perInstall = perI ?? Number(env.LIMIT_INSTALL || 10);
  const global = perG ?? Number(env.LIMIT_GLOBAL || 60);
  const okInstall = await takeQuota(env.DB, day, `${kind}:${install}`, perInstall);
  if (!okInstall) return json({ error: 'quota_install' }, 429);
  const okGlobal = await takeQuota(env.DB, day, `${kind}:*`, global);
  if (!okGlobal) return json({ error: 'quota_global' }, 429);
  return null;
}

async function studio(req, env) {
  const denied = await guard(req, env, 'img');
  if (denied) return denied;
  let body;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'json' }, 400);
  }
  const prompt = PROMPTS[body?.mode];
  if (!prompt) return json({ error: 'mode' }, 400);
  if (typeof body.image !== 'string' || body.image.length > MAX_IMAGE_BYTES * 1.4) return json({ error: 'image' }, 413);
  let bytes;
  try {
    bytes = b64ToBytes(body.image);
  } catch {
    return json({ error: 'image' }, 400);
  }
  if (bytes.length < 100 || bytes.length > MAX_IMAGE_BYTES) return json({ error: 'image' }, 413);
  const form = new FormData();
  form.append('prompt', prompt);
  form.append('input_image_0', new Blob([bytes], { type: body.type === 'png' ? 'image/png' : 'image/jpeg' }));
  form.append('width', '768');
  form.append('height', '768');
  const r = new Request('http://internal', { method: 'POST', body: form });
  try {
    const out = await env.AI.run(IMAGE_MODEL, {
      multipart: { body: r.body, contentType: r.headers.get('content-type') },
    });
    if (!out || typeof out.image !== 'string' || out.image.length < 100) return json({ error: 'empty' }, 502);
    return json({ image: out.image, type: 'jpeg' });
  } catch (e) {
    return json({ error: 'ai', detail: String((e && e.message) || e).slice(0, 200) }, 502);
  }
}

async function suggest(req, env) {
  const denied = await guard(req, env, 'txt');
  if (denied) return denied;
  let body;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'json' }, 400);
  }
  const name = typeof body?.name === 'string' ? body.name.replace(/\s+/g, ' ').trim().slice(0, 80) : '';
  const category = typeof body?.category === 'string' ? body.category.replace(/\s+/g, ' ').trim().slice(0, 40) : '';
  if (!name) return json({ error: 'name' }, 400);
  const messages = [
    {
      role: 'system',
      content:
        'You write short Arabic marketing copy for product posters. Reply with ONE JSON object only, no markdown: {"tagline": "...", "highlights": ["...","...","..."], "features": ["...","...","...","..."]}. tagline: 3-5 words. highlights: exactly 3 items of 2-3 words. features: exactly 4 items of 2-4 words. Use only claims that follow from the product name. Never invent numbers, prices, certifications, health claims or materials not in the name.',
    },
    { role: 'user', content: `المنتج: ${name}${category ? `\nالتصنيف: ${category}` : ''}` },
  ];
  try {
    const out = await env.AI.run(TEXT_MODEL, { messages, max_tokens: 300, temperature: 0.4 });
    const text = out?.response ?? out?.choices?.[0]?.message?.content ?? '';
    const s = parseSuggestion(text);
    if (!s) return json({ error: 'parse' }, 502);
    return json(s);
  } catch (e) {
    return json({ error: 'ai', detail: String((e && e.message) || e).slice(0, 200) }, 502);
  }
}


export function parseDescribe(text) {
  let o;
  if (text && typeof text === 'object') o = text;
  else {
    const m = /\{[\s\S]*\}/.exec(String(text || ''));
    if (!m) return null;
    try {
      o = JSON.parse(m[0]);
    } catch {
      return null;
    }
  }
  const s = (v, n) => (typeof v === 'string' ? v.replace(/\s+/g, ' ').trim().slice(0, n) : '');
  const name = s(o.name, 60);
  const category = s(o.category, 30);
  const description = s(o.description, 160);
  if (!name) return null;
  return { name, category, description };
}

async function describe(req, env) {
  const denied = await guard(req, env, 'vis');
  if (denied) return denied;
  let body;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'json' }, 400);
  }
  if (typeof body?.image !== 'string' || body.image.length > MAX_IMAGE_BYTES * 1.4) return json({ error: 'image' }, 413);
  let bytes;
  try {
    bytes = b64ToBytes(body.image);
  } catch {
    return json({ error: 'image' }, 400);
  }
  if (bytes.length < 100 || bytes.length > MAX_IMAGE_BYTES) return json({ error: 'image' }, 413);
  const mime = body.type === 'png' ? 'image/png' : 'image/jpeg';
  try {
    const out = await env.AI.run(VISION_MODEL, {
      messages: [
        { role: 'system', content: DESCRIBE_SYSTEM },
        {
          role: 'user',
          content: [
            { type: 'text', text: 'حدد المنتج' },
            { type: 'image_url', image_url: { url: `data:${mime};base64,${body.image}` } },
          ],
        },
      ],
      max_tokens: 300,
      temperature: 0.1,
    });
    const text = out?.response ?? out?.choices?.[0]?.message?.content ?? '';
    const d = parseDescribe(text);
    if (!d) return json({ error: 'parse' }, 502);
    return json(d);
  } catch (e) {
    return json({ error: 'ai', detail: String((e && e.message) || e).slice(0, 200) }, 502);
  }
}

const CHAT_SYSTEM = `أنت "مساعد فاتورة" لتاجر خليجي. تساعده يجهّز بطاقة منتج جاهزة للبيع.
تعرف أحياناً اسم المنتج من صورته (draft). مهمتك كل دور:
1) استخرج من آخر رسالة للتاجر أي معلومة: السعر (رقم)، الوحدة (حبة/كرتون/دزينة/كيلو)، العبوة (مثل 12 حبة)، الكمية، العرض (جديد أو خصم)، وتصحيح الاسم أو التصنيف.
2) اسأل سؤالاً واحداً قصيراً بعربية خليجية طبيعية عن أهم معلومة ناقصة بهذا الترتيب: السعر ثم الوحدة أو العبوة ثم هل فيه عرض.
3) لا تخترع معلومات ولا أسعاراً. إذا قال "لا" أو "بدون" لشيء، ضع له قيمة فارغة ولا تسأل عنه مرة ثانية.
4) إذا اكتمل السعر والوحدة (وسُئل عن العرض) اجعل done=true وقل له إن البطاقة جاهزة.
أخرج JSON فقط بلا أي نص آخر:
{"reply":"...","fields":{"name":null,"category":null,"price":null,"unit":null,"pack":null,"quantity":null,"offer":null},"done":false}`;

function cleanStr(v, max) {
  return typeof v === 'string' ? v.replace(/\s+/g, ' ').trim().slice(0, max) : '';
}

export function parseChat(text) {
  let o = text;
  if (typeof o === 'string') {
    const m = o.match(/\{[\s\S]*\}/);
    if (!m) return null;
    try {
      o = JSON.parse(m[0]);
    } catch {
      return null;
    }
  }
  if (!o || typeof o !== 'object') return null;
  const reply = cleanStr(o.reply, 300);
  if (!reply) return null;
  const f = o.fields && typeof o.fields === 'object' ? o.fields : {};
  let price = f.price;
  if (typeof price === 'string') price = Number(price.replace(/[^\d.]/g, ''));
  if (typeof price !== 'number' || !isFinite(price) || price <= 0 || price > 10000000) price = null;
  return {
    reply,
    fields: {
      name: cleanStr(f.name, 60),
      category: cleanStr(f.category, 30),
      price,
      unit: cleanStr(f.unit, 20),
      pack: cleanStr(f.pack, 30),
      quantity: cleanStr(f.quantity, 30),
      offer: cleanStr(f.offer, 24),
    },
    done: o.done === true,
  };
}

async function chat(req, env) {
  const denied = await guard(req, env, 'chat', Number(env.LIMIT_CHAT_INSTALL || 40), Number(env.LIMIT_CHAT_GLOBAL || 150));
  if (denied) return denied;
  let body;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'json' }, 400);
  }
  const msgs = Array.isArray(body?.messages) ? body.messages.slice(-8) : [];
  const clean = msgs
    .filter((m) => m && (m.role === 'user' || m.role === 'assistant') && typeof m.content === 'string')
    .map((m) => ({ role: m.role, content: m.content.slice(0, 400) }));
  if (clean.length === 0 || clean[clean.length - 1].role !== 'user') return json({ error: 'messages' }, 400);
  const d = body.draft && typeof body.draft === 'object' ? body.draft : {};
  const ctx = `معلومات المنتج الحالية: ${JSON.stringify({
    name: cleanStr(d.name, 60),
    category: cleanStr(d.category, 30),
    price: typeof d.price === 'number' ? d.price : null,
    unit: cleanStr(d.unit, 20),
    pack: cleanStr(d.pack, 30),
    offer: cleanStr(d.offer, 24),
    offerAsked: d.offerAsked === true,
  })}`;
  try {
    const out = await env.AI.run(TEXT_MODEL, {
      messages: [{ role: 'system', content: CHAT_SYSTEM + '\n' + ctx }, ...clean],
      max_tokens: 300,
      temperature: 0.2,
    });
    const text = out?.response ?? out?.choices?.[0]?.message?.content ?? '';
    const r = parseChat(text);
    if (!r) return json({ error: 'parse' }, 502);
    return json(r);
  } catch (e) {
    return json({ error: 'ai', detail: String((e && e.message) || e).slice(0, 200) }, 502);
  }
}

const SCAN_SYSTEM = `أنت قارئ مستندات لتطبيق فاتورة (عربي وإنجليزي). اقرأ صورة المستند كما هي دون اختراع.
أخرج JSON فقط:
{"doc_type":"invoice|receipt|voucher|contract|id|statement|letter|other","title":"عنوان قصير","text":"كل النص المقروء بالترتيب","fields":{"vendor":"","date":"YYYY-MM-DD أو فارغ","invoice_number":"","vat_number":"","currency":"","subtotal":null,"vat":null,"total":null},"items":[{"name":"","qty":null,"price":null}]}
قواعد: الحقل غير الموجود اتركه فارغاً أو null. الأرقام أرقام لاتينية. لا تخمّن مبلغاً غير مكتوب. لو المستند بطاقة هوية لا تنقل رقم الهوية في fields (فقط في text).`;

const DOC_TYPES = ['invoice', 'receipt', 'voucher', 'contract', 'id', 'statement', 'letter', 'other'];

function num(v) {
  if (typeof v === 'string') v = Number(v.replace(/[^\d.]/g, ''));
  return typeof v === 'number' && isFinite(v) && v >= 0 && v < 1e11 ? v : null;
}

export function parseScan(text) {
  let o = text;
  if (typeof o === 'string') {
    const m = o.match(/\{[\s\S]*\}/);
    if (!m) return null;
    try {
      o = JSON.parse(m[0]);
    } catch {
      return null;
    }
  }
  if (!o || typeof o !== 'object') return null;
  const f = o.fields && typeof o.fields === 'object' ? o.fields : {};
  const date = cleanStr(f.date, 10);
  const items = Array.isArray(o.items)
    ? o.items
        .slice(0, 60)
        .map((i) => ({ name: cleanStr(i?.name, 80), qty: num(i?.qty), price: num(i?.price) }))
        .filter((i) => i.name)
    : [];
  const out = {
    doc_type: DOC_TYPES.includes(o.doc_type) ? o.doc_type : 'other',
    title: cleanStr(o.title, 60),
    text: typeof o.text === 'string' ? o.text.slice(0, 8000) : '',
    fields: {
      vendor: cleanStr(f.vendor, 80),
      date: /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : '',
      invoice_number: cleanStr(f.invoice_number, 40),
      vat_number: cleanStr(f.vat_number, 20),
      currency: cleanStr(f.currency, 8),
      subtotal: num(f.subtotal),
      vat: num(f.vat),
      total: num(f.total),
    },
    items,
  };
  return out.text || out.items.length || out.fields.total != null ? out : null;
}

async function scan(req, env) {
  const denied = await guard(req, env, 'scan', 12, 40);
  if (denied) return denied;
  let body;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'json' }, 400);
  }
  if (typeof body?.image !== 'string' || body.image.length > MAX_IMAGE_BYTES * 1.4) return json({ error: 'image' }, 413);
  let bytes;
  try {
    bytes = b64ToBytes(body.image);
  } catch {
    return json({ error: 'image' }, 400);
  }
  if (bytes.length < 100 || bytes.length > MAX_IMAGE_BYTES) return json({ error: 'image' }, 413);
  const mime = body.type === 'png' ? 'image/png' : 'image/jpeg';
  try {
    const out = await env.AI.run(VISION_MODEL, {
      messages: [
        { role: 'system', content: SCAN_SYSTEM },
        {
          role: 'user',
          content: [
            { type: 'text', text: 'اقرأ هذا المستند' },
            { type: 'image_url', image_url: { url: `data:${mime};base64,${body.image}` } },
          ],
        },
      ],
      max_tokens: 1800,
      temperature: 0,
    });
    const text = out?.response ?? out?.choices?.[0]?.message?.content ?? '';
    const d = parseScan(text);
    if (!d) return json({ error: 'parse' }, 502);
    return json(d);
  } catch (e) {
    return json({ error: 'ai', detail: String((e && e.message) || e).slice(0, 200) }, 502);
  }
}

export async function handle(req, env) {
  const p = new URL(req.url).pathname;
  if (p === '/v1/studio') return studio(req, env);
  if (p === '/v1/suggest') return suggest(req, env);
  if (p === '/v1/describe') return describe(req, env);
  if (p === '/v1/chat') return chat(req, env);
  if (p === '/v1/scan') return scan(req, env);
  if (p === '/v1/health') return json({ ok: true });
  return json({ error: 'not_found' }, 404);
}

export default { fetch: (req, env) => handle(req, env) };
