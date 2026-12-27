import { ApiError } from "./service.js";

const MAX_BODY = 16 * 1024;

async function readJson(request) {
  let size = 0;
  const chunks = [];
  for await (const chunk of request.body ?? []) {
    size += chunk.length;
    if (size > MAX_BODY)
      throw new ApiError(413, "too_large", "Request body is too large");
    chunks.push(chunk);
  }
  if (!size) return {};
  try {
    const body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    if (body && typeof body === "object" && !Array.isArray(body)) return body;
  } catch {
    /* reported below */
  }
  throw new ApiError(400, "bad_request", "Body must be a JSON object");
}

function routes(service) {
  // [method, pattern, handler(me, body, param, query)]
  return [
    ["PUT", /^\/v1\/device$/, (me, body) => service.setDevice(me, body)],
    ["DELETE", /^\/v1\/me$/, (me) => service.deleteAccount(me)],
    ["POST", /^\/v1\/invites$/, (me, body) => service.createInvite(me, body)],
    [
      "POST",
      /^\/v1\/invites\/([\w-]+)\/accept$/,
      (me, _, id) => service.acceptInvite(me, id),
    ],
    ["GET", /^\/v1\/pair$/, (me) => service.pairState(me)],
    ["DELETE", /^\/v1\/pair$/, (me) => service.unpair(me)],
    [
      "POST",
      /^\/v1\/pair\/approve$/,
      (me, body) => service.approvePair(me, body),
    ],
    ["PUT", /^\/v1\/pair\/limit$/, (me, body) => service.setDailyMax(me, body)],
    [
      "PUT",
      /^\/v1\/exact-requests$/,
      (me, body) => service.setExactRequests(me, body),
    ],
    ["POST", /^\/v1\/checks$/, (me, body) => service.createCheck(me, body)],
    [
      "GET",
      /^\/v1\/checks$/,
      (me, _, __, query) =>
        service.listChecks(me, { before: query.get("before") }),
    ],
    [
      "GET",
      /^\/v1\/checks\/([\w-]+)$/,
      (me, _, id) => service.getCheck(me, id),
    ],
    [
      "POST",
      /^\/v1\/checks\/([\w-]+)\/answer$/,
      (me, body, id) => service.answerCheck(me, id, body),
    ],
    [
      "POST",
      /^\/v1\/checks\/([\w-]+)\/waiting$/,
      (me, body, id) => service.markWaiting(me, id, body),
    ],
    ["PUT", /^\/v1\/status$/, (me, body) => service.setStatus(me, body)],
    [
      "DELETE",
      /^\/v1\/status$/,
      (me, _, __, query) =>
        service.clearStatus(me, {
          revision: query.has("revision")
            ? Number(query.get("revision"))
            : undefined,
        }),
    ],
  ];
}

/** One subscriber usually has a whole IPv6 /64, so its addresses count as one. */
export function network(address) {
  if (!address?.includes(":")) return address ?? "unknown";
  if (address.includes(".")) return address.split(":").at(-1); // IPv4 inside IPv6
  const [head, tail] = address
    .split("::")
    .map((part) => part.split(":").filter(Boolean));
  const zeros = tail ? 8 - head.length - tail.length : 0;
  return [...head, ...Array(Math.max(0, zeros)).fill("0"), ...(tail ?? [])]
    .slice(0, 4)
    .map((group) => Number.parseInt(group, 16).toString(16))
    .join(":");
}

/** Fixed window, held in memory. Enough to stop one address mass-registering. */
function limiter(max, windowMs) {
  let started = Date.now();
  let counts = new Map();
  return (key) => {
    if (Date.now() - started > windowMs) {
      started = Date.now();
      counts = new Map();
    }
    if (counts.size >= 10_000 && !counts.has(key))
      throw new ApiError(429, "rate_limited", "Too many requests");
    const count = (counts.get(key) ?? 0) + 1;
    counts.set(key, count);
    if (count > max)
      throw new ApiError(429, "rate_limited", "Too many requests");
  };
}

function reply(status, body) {
  return Response.json(body, {
    status,
    headers: { "cache-control": "no-store" },
  });
}

export const tooManyRequests = () =>
  reply(429, { error: "rate_limited", message: "Too many requests" });

/** Turns a Request into a Response. */
export function createHandler(
  service,
  {
    pushCheck,
    securityTxt,
    registrationsPerHour = 20,
    allRegistrationsPerHour = 300,
    requestsPerMinute = 120,
  } = {},
) {
  const table = routes(service);
  const limitRegistration = limiter(registrationsPerHour, 60 * 60 * 1000);
  const limitAllRegistrations = limiter(
    allRegistrationsPerHour,
    60 * 60 * 1000,
  );
  // The app asks at most every third second, while someone looks at an open check.
  const limitAccount = limiter(requestsPerMinute, 60 * 1000);
  const limitPushCheck = limiter(10, 60 * 60 * 1000);

  async function handle(request) {
    const { method } = request;
    const { pathname, searchParams } = new URL(request.url);
    if (method === "GET" && pathname === "/health")
      return { ok: true, push: Boolean(pushCheck) };
    if (method === "GET" && pathname === "/push-check") {
      if (!pushCheck)
        throw new ApiError(404, "push_off", "APNS_KEY is not set");
      // For setting up. After that it would only be something to abuse.
      if (service.hasDevices())
        throw new ApiError(
          404,
          "setup_done",
          "Closed, since a phone is connected. Use npm run logs instead",
        );
      limitPushCheck("all");
      return pushCheck();
    }
    if (method === "POST" && pathname === "/v1/register") {
      limitRegistration(network(request.headers.get("cf-connecting-ip")));
      limitAllRegistrations("all");
      return service.register(await readJson(request));
    }
    const token = /^Bearer (\S+)$/.exec(
      request.headers.get("authorization") ?? "",
    )?.[1];
    limitAccount(service.authenticate(token).id);
    const body = await readJson(request);
    // Read again after the wait, in which another request may have changed the account.
    const me = service.authenticate(token);
    for (const [routeMethod, pattern, handler] of table) {
      const match = routeMethod === method && pattern.exec(pathname);
      if (match) return handler(me, body, match[1], searchParams);
    }
    throw new ApiError(404, "not_found", "No such endpoint");
  }

  return async (request) => {
    // How to report a vulnerability. The signed file is on the site.
    if (
      securityTxt &&
      ["GET", "HEAD"].includes(request.method) &&
      new URL(request.url).pathname === "/.well-known/security.txt"
    )
      return new Response(null, {
        status: 301,
        headers: { location: securityTxt },
      });
    let status = 200;
    let body;
    try {
      body = (await handle(request)) ?? {};
    } catch (error) {
      if (error instanceof ApiError) {
        status = error.status;
        body = { error: error.code, message: error.message };
      } else {
        console.error(error);
        status = 500;
        body = { error: "internal", message: "Something went wrong" };
      }
    }
    return reply(status, body);
  };
}
