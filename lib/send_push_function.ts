// Supabase Edge Function: send-push
// Receives {items:[{user_id, code, tab, request_id, params}]} from the database
// (via pg_net) and sends Firebase Cloud Messaging notifications.
//
// Required secrets (Project Settings > Edge Functions > Secrets):
//   PUSH_SECRET          any long random text (same value as push_config.secret)
//   FCM_SERVICE_ACCOUNT  the full JSON of the Firebase service account key
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

type Item = {
  user_id: string;
  code: string;
  tab: string;
  request_id?: string | null;
  params?: Record<string, unknown>;
};

const CHANNEL_ID = "alzalab_alerts";

function money(v: unknown): string {
  const n = Number(v ?? 0);
  return n.toLocaleString("en-US", { maximumFractionDigits: 2 }) + " ر.ي";
}

function deriveNotifKey(it: Item): string {
  const reqId = String(it.request_id ?? "").trim();
  const tab = String(it.tab ?? "").trim();
  if (tab === "phones" || it.code === "pc_note") return "pc";
  if (it.code === "msg_general") return "msg:general";
  if (it.code === "msg_private") return "msg:private";
  if (it.code === "periodic_paid" || it.code === "periodic_disputed") return "periodic";
  if (it.code === "sug_reply") return "sug";
  if (it.code === "task_reminder" && reqId.length > 0) return `task_rem:${reqId}`;
  if (
    (it.code === "task_directive_new" ||
      it.code === "task_directive_status" ||
      it.code === "task_directive_reply") &&
    reqId.length > 0
  ) {
    return `task_dir:${reqId}`;
  }
  if (reqId.length > 0) {
    switch (it.code) {
      case "review_new":
        return `req:${reqId}:review`;
      case "disputed":
        return `req:${reqId}:disputed`;
      case "awaiting_amount":
        return `req:${reqId}:awaiting`;
      case "ready_deposit":
      case "ready_cash":
        return `req:${reqId}:disburse`;
      case "disbursed":
      case "disbursed_helper":
        return `req:${reqId}:receipt`;
      default:
        return `req:${reqId}:info`;
    }
  }
  return "";
}

function compose(it: Item): { title: string; body: string } {
  const p = it.params ?? {};
  const who = String(p.who ?? "موظف");
  const amt = money(p.amount);
  const wallet = String(p.wallet ?? "");
  switch (it.code) {
    case "review_new":
      return {
        title: "طلب جديد للمراجعة",
        body: p.direct
          ? "وجّه إليك " + (who) + " طلباً بمبلغ " + (amt) + " للاعتماد."
          : "قدّم " + (who) + " طلباً بمبلغ " + (amt) + ". راجعه واعتمده.",
      };
    case "awaiting_amount":
      return {
        title: "تعديل على مبلغ طلبك",
        body: "وافق المدير على مبلغ " + (amt) + " فقط" +
          (p.original ? " (المبلغ الذي طلبته: " + (money(p.original)) + ")." : "."),
      };
    case "approved_helper":
      return { title: "تم قبول الطلب", body: "اعتُمد الطلب الذي قدّمته لـ " + (who) + " بمبلغ " + (amt) + "." };
    case "approved_mine_deposit":
      return { title: "تم قبول طلبك", body: "تم قبول طلب الإيداع بمبلغ " + (amt) + " على " + (wallet) + ". سيتم الإيداع قريباً." };
    case "approved_mine_cashier":
      return { title: "تم قبول طلبك", body: "تم قبول طلبك في سحب مبلغ " + (amt) + ". نفّذ صرفه من تبويب «الصرف»." };
    case "approved_mine":
      return { title: "تم قبول طلبك", body: "تم قبول طلبك في سحب مبلغ " + (amt) + ". اذهب لاستلامه من أمين الصندوق." };
    case "ready_deposit":
      return { title: "طلب إيداع جاهز", body: "اعتُمد إيداع " + (amt) + " لـ " + (who) + " على " + (wallet) + ". نفّذه من تبويب «الصرف»." };
    case "ready_cash":
      return { title: "طلب جاهز للصرف", body: "اعتُمد طلب " + (who) + " بمبلغ " + (amt) + ". جاهز للصرف." };
    case "rejected_mine": {
      const why = String(p.reason ?? "").trim();
      return { title: "تم رفض طلبك", body: "رُفض طلبك بمبلغ " + (amt) + "." + (why ? " السبب: " + (why) : "") };
    }
    case "rejected_helper":
      return { title: "تم رفض الطلب", body: "رُفض الطلب الذي قدّمته لـ " + (who) + " بمبلغ " + (amt) + "." };
    case "disbursed":
      return { title: "تم صرف المبلغ", body: "تم صرف مبلغ " + (amt) + ". افتح التطبيق وأكّد الاستلام." };
    case "disbursed_helper":
      return { title: "تم صرف المبلغ", body: "صُرف مبلغ " + (amt) + " لـ " + (who) + ". أكّد الاستلام نيابةً عنه." };
    case "disputed":
      return { title: "اعتراض على الاستلام", body: "أفاد " + (who) + " بأنه لم يستلم مبلغ " + (amt) + ". راجع الأمر من تبويب «المراجعة»." };
    case "msg_general":
      return { title: "رسالة عامة جديدة", body: (who) + ": " + (String(p.snippet ?? "")) };
    case "msg_private":
      return { title: "رسالة خاصة من " + (who), body: String(p.snippet ?? "") };
    case "pc_note": {
      const cur: Record<string, string> = { YER: "ر.ي", USD: "دولار", SAR: "ر.س" };
      const c = cur[String(p.cur ?? "YER")] ?? String(p.cur ?? "");
      const fmt = (v: unknown) => Number(v ?? 0).toLocaleString("en-US", { maximumFractionDigits: 2 }) + " " + (c);
      const act = String(p.action ?? "add");
      const credit = p.side === "credit";
      const desc = String(p.desc ?? "").trim();
      const bal = Number(p.bal ?? 0);
      const head = act === "delete" ? "حذف قيد" : (act === "edit" ? "تعديل قيد" : "قيد جديد");
      let body = (act === "delete" ? "تم حذف قيد: " : (act === "edit" ? "تم تعديل قيد: " : "")) +
        (credit ? "قيدنا لكم مبلغ " : "قيدنا عليكم مبلغ ") + (fmt(p.amount));
      if (desc) body += " مقابل " + (desc);
      body += ".";
      if (bal === 0) body += " الرصيد صفر.";
      else body += (bal > 0 ? " الرصيد لكم " : " الرصيد عليكم ") + (fmt(Math.abs(bal))) + ".";
      return { title: head + " - نقدية الجوالات", body: body };
    }
    case "sug_reply": {
      const reacts: Record<string, string> = {
        seen: "تم الاطلاع على اقتراحك",
        like: "أعجبنا اقتراحك",
        thanks: "شكراً لك على اقتراحك",
        will_do: "سننفّذ اقتراحك",
      };
      const r = reacts[String(p.reaction ?? "")] ?? "";
      const t = String(p.text ?? "").trim();
      return {
        title: "رد الإدارة على اقتراحك",
        body: [r, t].filter((x) => x.length > 0).join(" - ") || "ردّت الإدارة على اقتراحك.",
      };
    }
    case "periodic_paid":
      return {
        title: "صرف مصروف دوري",
        body: "صُرف لك مبلغ " + (amt) + " (" + (String(p.title ?? "")) + "). افتح التطبيق وأكّد الاستلام.",
      };
    case "periodic_disputed":
      return {
        title: "اعتراض على مصروف دوري",
        body: "أفاد " + (who) + " بأنه لم يستلم «" + (String(p.title ?? "")) + "». راجع الأمر.",
      };
    case "staff_entry": {
      const names: Record<string, string> = {
        bonus: "إضافي", penalty: "خصم", installment: "قسط سلفة",
        journal_debit: "قيد مدين", journal_credit: "قيد دائن",
        salary_part: "دفعة راتب", salary_proof: "إثبات راتب",
      };
      const k = String(p.kind ?? "");
      const nm = names[k] ?? "قيد";
      const act = String(p.action ?? "add");
      const void_ = act === "void" || act === "delete";
      const desc = String(p.desc ?? "").trim();
      const whats: Record<string, string> = {
        bonus: "أُضيف لحسابك إضافي بمبلغ ",
        penalty: "سُجّل عليك خصم بمبلغ ",
        installment: "سُجّل لحسابك قسط سلفة بمبلغ ",
        journal_debit: "سُجّل عليك قيد مدين بمبلغ ",
        journal_credit: "سُجّل لك قيد دائن بمبلغ ",
        salary_part: "أُنزل لحسابك قسط من راتبك بمبلغ ",
        salary_proof: "أُثبت راتبك الشهري بمبلغ ",
      };
      const what = whats[k] ?? "سُجّل لحسابك قيد بمبلغ ";
      return {
        title: void_ ? ("إلغاء " + nm) : (act === "edit" ? ("تعديل قيد " + nm) : ("قيد جديد: " + nm)),
        body: (void_ ? ("أُلغي " + nm + " بمبلغ " + amt)
          : (act === "edit" ? ("عُدّل قيد " + nm + " ليصبح بمبلغ " + amt) : (what + amt))) + (desc ? " - " + desc : "") + ".",
      };
    }
    case "task_directive_new":
      return {
        title: "توجيه مهمة جديد من " + who,
        body: String(p.title ?? "لديك مهمة موجهة جديدة"),
      };
    case "task_directive_status": {
      const st = String(p.status ?? "");
      const stLabel = st === "done"
        ? "تم تنفيذ المهمة"
        : (st === "not_done"
          ? "تعذر تنفيذ المهمة"
          : (st === "closed" ? "تم اعتماد إغلاق التوجيه" : "تحديث حالة التوجيه"));
      const note = String(p.note ?? "").trim();
      return {
        title: stLabel + " - " + who,
        body: String(p.title ?? "") + (note ? " (" + note + ")" : ""),
      };
    }
    case "task_directive_reply":
      return {
        title: "رد جديد على التوجيه من " + who,
        body: String(p.title ?? "") + (p.body ? ": " + String(p.body) : ""),
      };
    case "task_reminder":
      return {
        title: "تذكير بمهمة مجدولة",
        body: String(p.title ?? "حان موعد تنفيذ المهمة"),
      };
    default:
      return { title: "الزلب موبايل", body: "لديك إشعار جديد" };
  }
}

// ---------- Google OAuth for FCM HTTP v1 ----------
let cached: { token: string; exp: number } | null = null;

function b64url(data: ArrayBuffer | Uint8Array | string): string {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : data instanceof Uint8Array ? data : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function accessToken(sa: { client_email: string; private_key: string }): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;

  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode((header) + "." + (claim)),
  );
  const jwt = (header) + "." + (claim) + "." + (b64url(sig));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const j = await res.json();
  if (!j.access_token) throw new Error("oauth failed: " + JSON.stringify(j));
  cached = { token: j.access_token as string, exp: now + Number(j.expires_in ?? 3600) };
  return cached.token;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_SECRET");
  if (!secret || req.headers.get("x-push-secret") !== secret) {
    return new Response("forbidden", { status: 403 });
  }

  let items: Item[] = [];
  try {
    const body = await req.json();
    items = Array.isArray(body.items) ? body.items : [];
  } catch (_) {
    return new Response("bad request", { status: 400 });
  }
  if (items.length === 0) return Response.json({ sent: 0 });

  const saRaw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!saRaw) return new Response("FCM_SERVICE_ACCOUNT missing", { status: 500 });
  const sa = JSON.parse(saRaw);

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  const userIds = [...new Set(items.map((i) => i.user_id))];
  const { data: rows, error } = await db
    .from("device_tokens")
    .select("token, user_id")
    .in("user_id", userIds);
  if (error) return new Response("db error: " + error.message, { status: 500 });

  const byUser = new Map<string, string[]>();
  for (const r of rows ?? []) {
    const list = byUser.get(r.user_id as string) ?? [];
    list.push(r.token as string);
    byUser.set(r.user_id as string, list);
  }

  const at = await accessToken(sa);
  const url = "https://fcm.googleapis.com/v1/projects/" + (sa.project_id) + "/messages:send";
  let sent = 0;
  const dead: string[] = [];

  for (const it of items) {
    const { title, body } = compose(it);
    const notifKey = deriveNotifKey(it);
    for (const token of byUser.get(it.user_id) ?? []) {
      const res = await fetch(url, {
        method: "POST",
        headers: { Authorization: "Bearer " + (at), "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token,
            notification: { title, body },
            data: {
              tab: it.tab ?? "",
              request_id: it.request_id ?? "",
              code: it.code,
              notif_key: notifKey,
            },
            android: {
              priority: "HIGH",
              notification: {
                channel_id: CHANNEL_ID,
                sound: "default",
                ...(notifKey ? { tag: notifKey } : {}),
              },
            },
          },
        }),
      });
      if (res.ok) {
        sent++;
      } else {
        const t = await res.text();
        if (t.includes("UNREGISTERED") || t.includes("INVALID_ARGUMENT") || res.status === 404) {
          dead.push(token);
        } else {
          console.error("fcm error", res.status, t);
        }
      }
    }
  }

  if (dead.length > 0) await db.from("device_tokens").delete().in("token", dead);
  return Response.json({ sent, removed: dead.length });
});
