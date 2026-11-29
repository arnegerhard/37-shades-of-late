import { DurableObject } from "cloudflare:workers";
import { handleActivity, type ActivityEnv } from "./activities";
import { handleWidget, type WidgetEnv } from "./widgets";
import { BART_STOP, bartLines, bartMap, bartStops, handleBart, isBartLine } from "./bart";
import { ferriesWhole, ferryLineIds, ferryLines, ferryMap, ferryStops, handleFerry, isFerryStop, type FerryCity } from "./ferries";
import { handleNYC } from "./nyc";
import { handleSeattle } from "./seattle";
import { handleBoston } from "./boston";
import { handleChicago } from "./chicago";
import { handleDC } from "./dc";
import { handleLA } from "./la";
import { elevations, handleElevation } from "./elevation";
import { buildNetwork, searchTrips, type Network } from "./trips";
import { scheduledLines, type Schedule, type ScheduledLine } from "./schedule";
import { closestPerLine, hexColor, linePairs, linesAtStop, metersBetween, NEARBY_METERS, parseCSV, readZipEntry, simplify, type NearbyLine, type Polyline } from "./geo";

/**
 * Caching proxy for live transit data: 511.org for SF Muni (below) and BART's own feed (bart.ts), OneBusAway for Seattle
 * (see seattle.ts, served under /v1/seattle/...), the MTA's subway feeds for New York (see
 * nyc.ts, under /v1/nyc/...), the MBTA's API for Boston (see boston.ts, under /v1/boston/...) and the
 * CTA's Train and Bus Trackers for Chicago (see chicago.ts, under /v1/chicago/...) and WMATA's feeds for
 * Washington, D.C. (see dc.ts, under /v1/dc/...) and LA Metro's through Swiftly for Los Angeles (see la.ts,
 * under /v1/la/...).
 *
 * Every request goes through a single Durable Object, so all users share one cache and
 * one rate budget for the 511 API key (60 requests/hour by default). Departures come from a
 * single snapshot of every Muni stop, fetched from 511 in one call and refreshed every
 * SNAPSHOT_TTL_SECONDS by an alarm while anyone has asked for departures in the last few
 * minutes, so every stop and user shares the same, equally fresh data at a fixed cost of
 * about one 511 call per refresh. When the hourly budget is spent, the last snapshot is
 * served with `stale: true`.
 *
 *   GET /v1/lines                          all Muni lines
 *   GET /v1/lines/:line                    a line's directions and their stops (with coordinates) in order
 *   GET /v1/departures?stop=13254&line=37  upcoming departures at a stop for one line, with each
 *                                          live bus's current position. `line` and `direction` may
 *                                          be lists ("K,L,M" / "IB,IB,IB"): departures of all of
 *                                          them, merged by time, each tagged with its `line`. So may
 *                                          `stop`, a stop per line, for lines caught at a nearby stop
 *   GET /v1/stop?stop=15728                the lines serving a stop (with a bus coming, or scheduled to), with direction and
 *                                          destination (same for /v1/seattle/stop). A list of stops
 *                                          ("15728,13254") gives each line with its `stop`
 *   GET /v1/nearby?stop=15728&direction=IB the lines at a stop plus those at stops within 150 m going
 *                                          the same way, each with its stop and distance (same for
 *                                          /v1/seattle/nearby, where `direction` isn't needed)
 *   GET /v1/map                            every Muni line's route shape, for picking a line on a map
 *                                          (from DataSF's Muni Simple Routes; no 511 calls)
 *   GET /v1/stops                          every Muni stop and BART platform (BART's with their lines), for
 *                                          the map's stop dots (/v1/seattle/stops and /v1/nyc/stops list lines too)
 *   GET /v1/trip?from=lat,lon&to=lat,lon     the ways between two places by Muni, one ride or two, walks weighed by hills (trips.ts)
 *   GET /v1/elevation?points=lat,lon|…      meters above sea level for each point, for trips' walks (see elevation.ts)
 *   GET /v1/city                           the supported city nearest the caller ("sf", "seattle", "nyc", "boston", "chicago", "dc" or "la"),
 *                                          from Cloudflare's rough IP location; nothing is stored
 *   POST /v1/activity, /v1/activity/end    push updates for the app's Live Activities (see activities.ts)
 *   POST /v1/widget, /v1/widget/end        pushes nudging the app's widgets to fetch again (see widgets.ts)
 */

interface Env extends ActivityEnv, WidgetEnv {
  CACHE: DurableObjectNamespace<TransitCache>;
  API_KEY_511: string;
  HOURLY_BUDGET: string;
  SNAPSHOT_TTL_SECONDS: string;
  STATIC_TTL_SECONDS: string;
  ANALYTICS_ENGINE?: AnalyticsEngineDataset;
  /** OneBusAway Puget Sound key; the public, heavily rate-limited "TEST" key until it's set. */
  OBA_API_KEY?: string;
  /** The MBTA's V3 API key, for Boston (see boston.ts); 20 requests a minute without one. */
  MBTA_API_KEY?: string;
  /** The CTA's Train Tracker key and its Bus Tracker one, for Chicago's live times (see chicago.ts). */
  CTA_API_KEY?: string;
  CTA_BUS_KEY?: string;
  /** WMATA's API key, for Washington's live times (see dc.ts). */
  WMATA_API_KEY?: string;
  /** Swiftly's key for LA Metro's live times (see la.ts). */
  SWIFTLY_API_KEY?: string;
  /** Where the app's journeys are kept (see recordJourney, and migrations/). */
  JOURNEYS?: D1Database;
  /** MTA Bus Time key, for New York's buses; without it New York is the subway and PATH. */
  MTA_BUSTIME_KEY?: string;
}

const AGENCY = "SF";
const SITE = "https://37shadesoflate.com";

export default {
  // `ctx` is missing for the proxy's own calls to itself (activities.ts), which carry no journey.
  async fetch(request: Request, env: Env, ctx?: ExecutionContext): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (request.method === "POST" && (pathname === "/v1/activity" || pathname === "/v1/activity/end")) {
      if (pathname === "/v1/activity") await recordWatch(request, env);
      return handleActivity(request, env, pathname);
    }
    if (request.method === "POST" && (pathname === "/v1/widget" || pathname === "/v1/widget/end")) {
      return handleWidget(request, env, pathname);
    }
    if (request.method !== "GET") return json({ error: "method not allowed" }, 405);
    // These pages now live on the website; keep the old addresses (and their /privacy/,
    // /privacy.html spellings) working, since App Store Connect may still link here.
    const page = pathname.replace(/\/+$/, "").replace(/\.html$/, "");
    if (page === "/privacy" || page === "/support") return Response.redirect(`${SITE}${page}`, 301);
    if (page === "") return Response.redirect(SITE, 301);
    // Stored after the answer, so nobody waits on it.
    const journey = recordJourney(request, env);
    ctx?.waitUntil(journey);
    ctx?.waitUntil(recordPresence(request, env));
    // The app sending what's waiting of its journey on its own, as it goes away: nothing else to it.
    if (pathname === "/v1/journey") return json({}, 200, 0);
    recordUsage(request, env);
    if (pathname === "/v1/city") return json(whereabouts(request));
    if (pathname === "/v1/elevation") return handleElevation(new URL(request.url));
    // BART lives in San Francisco next to Muni (see bart.ts) but needs nothing from the shared
    // cache, so it's served right here, where a deploy takes effect at once: its lines and its
    // platforms' stops ("M16-1"), and added to Muni's line list and map.
    const url = new URL(request.url);
    const parts = pathname.split("/").filter(Boolean);
    // San Francisco's and Seattle's ferries (see ferries.ts) likewise: a ferry line or landing is
    // theirs to answer, and they're added to the city's line list, map and stops.
    const city: FerryCity = parts[1] === "seattle" ? "seattle" : "sf";
    const rest = city === "seattle" ? parts.slice(2) : parts.slice(1);
    const firstStop = (url.searchParams.get("stop") ?? "").split(",")[0];
    const ferryCity = !["nyc", "boston", "chicago", "dc", "la"].includes(parts[1] ?? "");
    if (ferryCity && ((rest[0] === "lines" && rest.length === 2
          && (await ferryLineIds(city).catch(() => new Set<string>())).has(decodeURIComponent(rest[1])))
        || (["stop", "nearby", "departures"].includes(rest[0] ?? "") && isFerryStop(city, firstStop)))) {
      const result = await handleFerry(city, rest, url);
      return json(result.body, result.status ?? 200, result.maxAge ?? 0);
    }
    const sfStop = firstStop;
    if ((parts[1] === "lines" && parts.length === 3 && isBartLine(decodeURIComponent(parts[2])))
        || (["stop", "nearby", "departures"].includes(parts[1] ?? "") && BART_STOP.test(sfStop))) {
      const result = await handleBart(parts.slice(1).join("/"), url);
      return json(result.body, result.status ?? 200, result.maxAge ?? 0);
    }
    // A fresh instance when its code must take over at once: a busy one (refreshing the Muni
    // snapshot) can keep serving the old code after a deploy. "-v4" for BART, "-v5" for Seattle's
    // doubled buses, "-v6" for Chicago, "-v7" for Washington, "-v8" for Los Angeles. Bump the suffix again if ever needed; the new one starts with
    // empty caches.
    const stub = env.CACHE.get(env.CACHE.idFromName(`${AGENCY}-v8`));
    const response = await stub.fetch(request);
    const list = ferryCity && rest.length === 1 ? rest[0] : undefined;
    if (response.ok && (list === "lines" || list === "map")) {
      const body: any = await response.json();
      const ferries = await (list === "map" ? ferryMap(city) : ferryLines(city)).catch(() => []);
      body.lines = [...body.lines, ...(city === "sf" ? (list === "map" ? bartMap() : bartLines()) : []), ...ferries];
      // Some ferries missing: the app doesn't keep this one (it would for a day), and asks again soon.
      if (!(await ferriesWhole(city))) {
        body.complete = false;
        return json(body, 200, 300);
      }
      return json(body, 200, 3600);
    }
    if (response.ok && list === "stops") {
      const body: any = await response.json();
      body.stops = [...body.stops, ...(city === "sf" ? bartStops() : []), ...(await ferryStops(city).catch(() => []))];
      if (!(await ferriesWhole(city))) {
        body.complete = false;
        return json(body, 200, 300);
      }
      return json(body, 200, 3600);
    }
    return response;
  },
} satisfies ExportedHandler<Env>;

// MARK: - Response shapes

/** Where a Muni stop is, and its name. */
type StopPlace = [lat: number, lon: number, name?: string];

interface Line {
  id: string;
  name: string;
  mode: string;
}

interface Stop {
  code: string;
  name: string;
  lat?: number;
  lon?: number;
}

interface Direction {
  id: string;
  name: string;
  destination: string;
  stops: Stop[];
}

interface Vehicle {
  lat: number;
  lon: number;
  bearing?: number;
}

interface Visit {
  line: string;
  direction: string;
  destination: string;
  time: string;
  live: boolean;
  vehicle?: Vehicle;
}

interface StopData {
  name: string;
  visits: Visit[];
}

interface Snapshot {
  fetchedAt: number;
  stops: Map<string, StopData>;
}

/** Keep refreshing the snapshot for this long after the last departures request. */
const ACTIVE_WINDOW_MS = 5 * 60_000;
/** How long after a refresh starts the new snapshot is reliably ready (511 takes ~1.5s). */
const REFRESH_LEAD_MS = 4_000;
/** The snapshot (~2 MB) is stored split across this many keys to stay under value size limits. */
const SNAPSHOT_SHARDS = 16;

interface CacheEntry<T> {
  data: T;
  fetchedAt: number;
}

class BudgetExhausted extends Error {}

class UpstreamError extends Error {
  constructor(readonly status: number) {
    super(`transit data source returned ${status}`);
  }
}

// MARK: - Durable Object

export class TransitCache extends DurableObject<Env> {
  private inFlight = new Map<string, Promise<CacheEntry<unknown>>>();
  // Cloudflare drops an idle Durable Object's memory after a few seconds, so the snapshot is
  // also saved to storage (SNAPSHOT_SHARDS rows per refresh) and reloaded after an eviction.
  private snapshot?: Snapshot;
  private snapshotLoad?: Promise<Snapshot>;
  private lastActivitySaved = 0;

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const parts = url.pathname.split("/").filter(Boolean);
    try {
      if (parts[0] !== "v1") return json({ error: "not found" }, 404);

      if (parts[1] === "nyc") {
        const result = await handleNYC(parts.slice(2), url, this.env.MTA_BUSTIME_KEY ? {
          cached: (key, ttl, load) => this.cached(key, ttl, load),
          peek: (key) => this.ctx.storage.get(key),
          apiKey: this.env.MTA_BUSTIME_KEY,
          staticTTL: this.staticTTL,
          rateLimited: () => new BudgetExhausted(),
          upstream: (status) => new UpstreamError(status),
        } : undefined);
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "chicago") {
        const result = await handleChicago(parts.slice(2), url, {
          cached: (key, ttl, load) => this.cached(key, ttl, load),
          trainKey: this.env.CTA_API_KEY,
          busKey: this.env.CTA_BUS_KEY,
        });
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "la") {
        const result = await handleLA(parts.slice(2), url, { apiKey: this.env.SWIFTLY_API_KEY });
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "dc") {
        const result = await handleDC(parts.slice(2), url, { apiKey: this.env.WMATA_API_KEY });
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "boston") {
        const result = await handleBoston(parts.slice(2), url, {
          cached: (key, ttl, load) => this.cached(key, ttl, load),
          apiKey: this.env.MBTA_API_KEY,
          rateLimited: () => new BudgetExhausted(),
          upstream: (status) => new UpstreamError(status),
        });
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "seattle") {
        const result = await handleSeattle(parts.slice(2), url, {
          cached: (key, ttl, load) => this.cached(key, ttl, load),
          peek: (key) => this.ctx.storage.get(key),
          apiKey: this.env.OBA_API_KEY || "TEST",
          staticTTL: this.staticTTL,
          rateLimited: () => new BudgetExhausted(),
          upstream: (status) => new UpstreamError(status),
        });
        return json(result.body, result.status ?? 200, result.maxAge ?? 0);
      }

      if (parts[1] === "lines" && parts.length === 2) {
        const { data, fetchedAt } = await this.cached("lines", this.staticTTL, () => this.fetchLines());
        return json({ lines: data, fetchedAt: iso(fetchedAt) }, 200, 3600);
      }

      if (parts[1] === "lines" && parts.length === 3) {
        const line = decodeURIComponent(parts[2]);
        try {
          const { data, fetchedAt } = await this.cached(`line-v2:${line}`, this.staticTTL, () => this.fetchLine(line));
          return json({ line, directions: data, fetchedAt: iso(fetchedAt) }, 200, 3600);
        } catch (error) {
          // A line not asked for before, with the hour's 511 budget spent: its stops from the timetable instead,
          // kept by the app a short while only, so it asks again for 511's once there's budget.
          const fromFeed = error instanceof BudgetExhausted ? await this.lineFromSchedule(line) : [];
          if (!fromFeed.length) throw error;
          return json({ line, directions: fromFeed, fetchedAt: iso(Date.now()) }, 200, 600);
        }
      }

      if (parts[1] === "map") {
        const { data, fetchedAt } = await this.cached("sf-map-v2", this.staticTTL, () => this.fetchMap());
        return json({ lines: data, fetchedAt: iso(fetchedAt) }, 200, 3600);
      }

      if (parts[1] === "trip") {
        const point = (name: string) => {
          const [lat, lon] = (url.searchParams.get(name) ?? "").split(",").map(Number);
          return Number.isFinite(lat) && Number.isFinite(lon) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180 ? [lat, lon] as [number, number] : null;
        };
        const from = point("from"), to = point("to");
        if (!from || !to) return json({ error: "from and to (lat,lon) are required" }, 400);
        // The network takes a few minutes to build the first time (every stop's height): meanwhile, ask again.
        const network = await Promise.race([this.network(), new Promise<null>((resolve) => setTimeout(() => resolve(null), 20_000))]);
        if (!network) return json({ error: "building the network, ask again in a minute" }, 503);
        const [fromHeight, toHeight] = await elevations([from, to]).catch(() => [null, null]);
        return json({ ways: searchTrips(network, from, to, fromHeight, toHeight) }, 200, 0);
      }

      if (parts[1] === "stops") {
        // Where each stop is; which lines stop there the app asks /stop, from the live snapshot.
        const [{ data, fetchedAt }, scheduled] = await Promise.all([
          this.cached("sf-stops-v2", this.staticTTL, () => this.fetchStopPlaces()),
          this.scheduled(),
        ]);
        // With the lines its schedule has stopping at each, so the app can leave off a kind of line's stops.
        const stops = Object.entries(data).map(([code, [lat, lon, name]]) => {
          const lines = [...new Set((scheduled[code] ?? []).map((l) => l.line))];
          return { code, lat: Math.round(lat * 1e5) / 1e5, lon: Math.round(lon * 1e5) / 1e5, ...(name ? { name } : {}), ...(lines.length ? { lines } : {}) };
        });
        return json({ stops, fetchedAt: iso(fetchedAt) }, 200, 3600);
      }

      if (parts[1] === "stop") {
        const stop = url.searchParams.get("stop");
        if (!stop || !/^\d+(,\d+)*$/.test(stop)) return json({ error: "stop (numeric) is required" }, 400);
        const [snapshot, scheduled] = await Promise.all([this.currentSnapshot(), this.scheduled()]);
        const data = snapshot.stops.get(stop.split(",")[0]);
        const at = (code: string) => withScheduled(linesAtStop(snapshot.stops.get(code)?.visits ?? []), scheduled[code]);
        if (!stop.includes(",")) return json({ stop: { code: stop, name: data?.name ?? "" }, lines: at(stop) });
        // Several stops, like those around a busy corner the map was tapped at: each line with its stop.
        const lines = stop.split(",").slice(0, 40).flatMap((code) => at(code).map((l) => ({ ...l, stop: code })));
        return json({ stop: { code: stop.split(",")[0], name: data?.name ?? "" }, lines });
      }

      if (parts[1] === "nearby") {
        const stop = url.searchParams.get("stop");
        if (!stop || !/^\d+$/.test(stop)) return json({ error: "stop (numeric) is required" }, 400);
        const direction = url.searchParams.get("direction") ?? "";
        const [snapshot, places, scheduled] = await Promise.all([
          this.currentSnapshot(),
          this.cached("sf-stops-v2", this.staticTTL, () => this.fetchStopPlaces()),
          this.scheduled(),
        ]);
        return json({ stop: { code: stop }, lines: this.nearby(stop, direction, snapshot, places.data, scheduled) });
      }

      if (parts[1] === "departures") {
        const stop = url.searchParams.get("stop");
        const line = url.searchParams.get("line");
        const direction = url.searchParams.get("direction");
        // `stop` may be a list too, a stop per line, for lines caught at a nearby stop.
        if (!stop || !/^\d+(,\d+)*$/.test(stop) || !line) {
          return json({ error: "stop (numeric) and line are required" }, 400);
        }
        const snapshot = await this.currentSnapshot();
        const firstStop = stop.split(",")[0];
        const data = snapshot.stops.get(firstStop);
        const now = Date.now();
        const wanted = linePairs(line, direction, stop);
        const departures = [...new Set(wanted.map((w) => w.stop))]
          .flatMap((code) => (snapshot.stops.get(code)?.visits ?? [])
            .filter((v) => wanted.some((w) => w.stop === code && w.line === v.line && (!w.direction || w.direction === v.direction))))
          .filter((v) => Date.parse(v.time) > now - 30_000)
          .sort((a, b) => Date.parse(a.time) - Date.parse(b.time))
          .map(({ line, time, live, destination, vehicle }) => ({ line, time, live, destination, vehicle }));
        const ttl = this.snapshotTTL * 1000;
        return json({
          stop: { code: firstStop, name: data?.name ?? "" },
          line,
          fetchedAt: iso(snapshot.fetchedAt),
          // When a newer snapshot will be ready to ask for; also what the app's bar counts down to.
          nextRefreshAt: iso(snapshot.fetchedAt + ttl + REFRESH_LEAD_MS),
          stale: now - snapshot.fetchedAt > ttl * 3,
          departures,
        });
      }

      return json({ error: "not found" }, 404);
    } catch (error) {
      if (error instanceof BudgetExhausted) {
        return json({ error: "rate limited, try again shortly" }, 503, 0, { "Retry-After": "120" });
      }
      if (error instanceof UpstreamError) return json({ error: error.message }, 502);
      return json({ error: String(error) }, 500);
    }
  }

  private get snapshotTTL() {
    return Number(this.env.SNAPSHOT_TTL_SECONDS) || 70;
  }

  /** The latest snapshot, refreshing it first if it's expired and the budget allows. */
  private async currentSnapshot(): Promise<Snapshot> {
    await this.noteActivity();
    const snapshot = this.snapshot ?? (await this.loadStoredSnapshot());
    if (snapshot && Date.now() - snapshot.fetchedAt < this.snapshotTTL * 1000) {
      await this.scheduleRefresh();
      return snapshot;
    }
    try {
      return await this.refreshSnapshot();
    } catch (error) {
      if (snapshot && (error instanceof BudgetExhausted || error instanceof UpstreamError)) return snapshot;
      throw error;
    }
  }

  private refreshSnapshot(): Promise<Snapshot> {
    this.snapshotLoad ??= (async () => {
      try {
        this.snapshot = await this.fetchSnapshot();
        await this.storeSnapshot(this.snapshot);
        return this.snapshot;
      } finally {
        this.snapshotLoad = undefined;
        await this.scheduleRefresh();
      }
    })();
    return this.snapshotLoad;
  }

  /** Records that someone wants departures, writing to storage at most once a minute. */
  private async noteActivity() {
    if (Date.now() - this.lastActivitySaved < 60_000) return;
    this.lastActivitySaved = Date.now();
    await this.ctx.storage.put("lastActivity", this.lastActivitySaved);
  }

  private async storeSnapshot(snapshot: Snapshot) {
    const shards: Record<string, StopData>[] = Array.from({ length: SNAPSHOT_SHARDS }, () => ({}));
    for (const [code, stop] of snapshot.stops) shards[Number(code) % SNAPSHOT_SHARDS][code] = stop;
    const entries: Record<string, unknown> = { "snapshot:fetchedAt": snapshot.fetchedAt };
    shards.forEach((shard, i) => (entries[`snapshot:${i}`] = shard));
    await this.ctx.storage.put(entries);
  }

  private async loadStoredSnapshot(): Promise<Snapshot | undefined> {
    const fetchedAt = await this.ctx.storage.get<number>("snapshot:fetchedAt");
    if (!fetchedAt) return undefined;
    const keys = Array.from({ length: SNAPSHOT_SHARDS }, (_, i) => `snapshot:${i}`);
    const shards = await this.ctx.storage.get<Record<string, StopData>>(keys);
    const stops = new Map<string, StopData>();
    for (const shard of shards.values()) for (const [code, stop] of Object.entries(shard)) stops.set(code, stop);
    this.snapshot = { fetchedAt, stops };
    return this.snapshot;
  }

  /** Arms the alarm for the next refresh, unless one is already set. */
  private async scheduleRefresh() {
    if ((await this.ctx.storage.getAlarm()) !== null) return;
    const due = (this.snapshot?.fetchedAt ?? 0) + this.snapshotTTL * 1000;
    await this.ctx.storage.setAlarm(Math.max(due, Date.now() + 5_000));
  }

  /** Refreshes the snapshot on schedule while someone is using the app; otherwise lets it lapse. */
  async alarm() {
    const lastActivity = (await this.ctx.storage.get<number>("lastActivity")) ?? 0;
    if (Date.now() - lastActivity > ACTIVE_WINDOW_MS) return;
    try {
      await this.refreshSnapshot();
    } catch {
      // Budget spent or 511 down: try again next interval.
      await this.ctx.storage.setAlarm(Date.now() + this.snapshotTTL * 1000);
    }
  }

  private get staticTTL() {
    return Number(this.env.STATIC_TTL_SECONDS) || 86400;
  }

  /**
   * Returns the cached value when it's fresh. Otherwise refreshes it from 511 if the hourly
   * budget allows, falling back to whatever is cached (however old) when it doesn't.
   */
  private async cached<T>(key: string, ttlSeconds: number, load: () => Promise<T>): Promise<CacheEntry<T>> {
    const existing = await this.ctx.storage.get<CacheEntry<T>>(key);
    if (existing && Date.now() - existing.fetchedAt < ttlSeconds * 1000) return existing;

    const pending = this.inFlight.get(key) as Promise<CacheEntry<T>> | undefined;
    if (pending) return pending;

    const refresh = (async () => {
      try {
        const entry = { data: await load(), fetchedAt: Date.now() };
        await this.ctx.storage.put(key, entry);
        return entry;
      } catch (error) {
        if (existing && (error instanceof BudgetExhausted || error instanceof UpstreamError)) return existing;
        throw error;
      } finally {
        this.inFlight.delete(key);
      }
    })();
    this.inFlight.set(key, refresh);
    return refresh;
  }

  /** Spends one request from the rolling hourly budget, or throws if none is left. `reserve`: the once-a-day
   *  feed downloads, which may dip into the few requests the budget keeps short of 511's 60 an hour, so the live
   *  times (which spend most of it) can't keep them from ever happening. */
  private async spendBudget(reserve = false) {
    const hourAgo = Date.now() - 3600_000;
    const calls = ((await this.ctx.storage.get<number[]>("budget")) ?? []).filter((t) => t > hourAgo);
    if (calls.length >= (Number(this.env.HOURLY_BUDGET) || 55) + (reserve ? 4 : 0)) throw new BudgetExhausted();
    calls.push(Date.now());
    await this.ctx.storage.put("budget", calls);
  }

  private async call511(path: string, params: Record<string, string>): Promise<any> {
    await this.spendBudget();
    const url = new URL(`https://api.511.org/transit/${path}`);
    url.search = new URLSearchParams({ ...params, api_key: this.env.API_KEY_511, format: "json" }).toString();
    const response = await fetch(url, { headers: { "Accept-Encoding": "gzip" } });
    if (response.status === 429) {
      // 511 thinks we're over; burn the rest of the budget so we back off for a while.
      await this.ctx.storage.put("budget", Array(Number(this.env.HOURLY_BUDGET) || 55).fill(Date.now()));
      throw new BudgetExhausted();
    }
    if (!response.ok) throw new UpstreamError(response.status);
    // 511 prefixes its JSON with a byte order mark.
    return JSON.parse((await response.text()).replace(/^﻿/, ""));
  }

  // MARK: 511 endpoints

  private async fetchLines(): Promise<Line[]> {
    const lines: any[] = await this.call511("lines", { operator_id: AGENCY });
    return lines
      .map((l) => ({ id: String(l.Id), name: titleCase(String(l.Name ?? "")), mode: String(l.TransportMode ?? "bus") }))
      .sort((a, b) => a.id.localeCompare(b.id, "en", { numeric: true }));
  }

  private async fetchLine(line: string): Promise<Direction[]> {
    const [body, stops] = await Promise.all([
      this.call511("patterns", { operator_id: AGENCY, line_id: line }),
      this.call511("stops", { operator_id: AGENCY, line_id: line }),
    ]);
    const locations = new Map<string, { lat: number; lon: number }>();
    for (const stop of stops.Contents?.dataObjects?.ScheduledStopPoint ?? []) {
      const lat = Number(stop.Location?.Latitude);
      const lon = Number(stop.Location?.Longitude);
      if (lat && lon) locations.set(String(stop.id), { lat, lon });
    }
    const names = new Map<string, string>((body.directions ?? []).map((d: any) => [d.DirectionId, d.Name]));
    const byDirection = new Map<string, any[]>();
    for (const pattern of body.journeyPatterns ?? []) {
      const list = byDirection.get(pattern.DirectionRef) ?? [];
      list.push(pattern);
      byDirection.set(pattern.DirectionRef, list);
    }

    return [...byDirection.entries()].map(([id, patterns]) => {
      const sequences = patterns.map(patternStops).sort((a, b) => b.length - a.length);
      const main = patterns.reduce((a, b) => (patternStops(b).length > patternStops(a).length ? b : a));
      return {
        id,
        name: names.get(id) ?? id,
        destination: main.DestinationDisplayView?.FontText || main.Name || "",
        stops: mergeSequences(sequences).map((stop) => ({ ...stop, ...locations.get(stop.code) })),
      };
    });
  }

  /** A line's directions from Muni's GTFS feed as last read (see `schedule`), each way's stop orders merged as
   *  `fetchLine` merges 511's, with where each stop is from its stops.txt: no 511 call beyond the feed's, read once a day. */
  private async lineFromSchedule(line: string): Promise<Direction[]> {
    const [{ patterns }, places] = await Promise.all([
      this.schedule(),
      this.cached("sf-stops-v2", this.staticTTL, () => this.fetchStopPlaces()).then((e) => e.data).catch(() => ({} as Record<string, StopPlace>)),
    ]);
    const ways = new Map<string, typeof patterns>();
    for (const pattern of patterns) {
      if (pattern.line === line) ways.set(pattern.direction, [...(ways.get(pattern.direction) ?? []), pattern]);
    }
    return [...ways.entries()].map(([id, list]) => {
      const sequences = list.map((p) => p.stops.map((code) => ({ code, name: places[code]?.[2] ?? code })))
        .sort((a, b) => b.length - a.length);
      const main = list.reduce((a, b) => (b.stops.length > a.stops.length ? b : a));
      return {
        id,
        name: id === "IB" ? "Inbound" : id === "OB" ? "Outbound" : id,
        destination: main.destination,
        stops: mergeSequences(sequences).map((stop) => {
          const at = places[stop.code];
          return at ? { ...stop, lat: at[0], lon: at[1] } : stop;
        }),
      };
    });
  }

  /**
   * Every Muni line's shape from DataSF's "Muni Simple Routes" (updated each service change),
   * matched to 511's line ids. Costs one 511 call at most, for the line names.
   */
  private async fetchMap() {
    const response = await fetch("https://data.sfgov.org/resource/9exe-acju.geojson?$limit=5000");
    if (!response.ok) throw new UpstreamError(response.status);
    const geojson: any = await response.json();
    const shapes = new Map<string, Polyline[]>();
    for (const feature of geojson.features ?? []) {
      // DataSF pads route numbers ("037", "008AX"); 511 doesn't ("37", "8AX"). Keep one
      // direction per line, which is enough to draw and tap it.
      const id = String(feature.properties?.lineabbr ?? "").replace(/^0+(?=\d)/, "");
      if (!id || feature.properties?.direction === "O" && shapes.has(id)) continue;
      const lines: number[][][] =
        feature.geometry?.type === "MultiLineString" ? feature.geometry.coordinates : [feature.geometry?.coordinates ?? []];
      const polylines = lines.map((line) => simplify(line.map(([lon, lat]) => [lat, lon] as [number, number])));
      if (!shapes.has(id) || feature.properties?.direction === "I") shapes.set(id, polylines);
    }
    const { data: lines } = await this.cached("lines", this.staticTTL, () => this.fetchLines());
    // Colors are nice to have: draw the map without them if Muni's feed can't be read today.
    const colors = await this.cached("sf-colors", this.staticTTL, () => this.fetchColors())
      .then((entry) => entry.data)
      .catch(() => ({}) as Record<string, { color?: string; textColor?: string }>);
    return lines
      .filter((line) => shapes.has(line.id))
      .map((line) => ({ ...line, ...colors[line.id], shapes: shapes.get(line.id)! }));
  }

  /** Muni's official route colors, from routes.txt in its GTFS feed (one 511 call a day). */
  private async fetchColors(): Promise<Record<string, { color?: string; textColor?: string }>> {
    await this.spendBudget();
    const url = `https://api.511.org/transit/datafeeds?api_key=${this.env.API_KEY_511}&operator_id=${AGENCY}`;
    const response = await fetch(url);
    if (!response.ok) throw new UpstreamError(response.status);
    const routes = await readZipEntry(await response.arrayBuffer(), "routes.txt");
    if (!routes) throw new UpstreamError(422);
    const colors: Record<string, { color?: string; textColor?: string }> = {};
    for (const route of parseCSV(routes)) {
      const id = route.route_short_name || route.route_id;
      if (id) colors[id] = { color: hexColor(route.route_color), textColor: hexColor(route.route_text_color) };
    }
    return colors;
  }

  /**
   * The lines at `stop` plus those at other stops within NEARBY_METERS going the same way, for
   * "Also fine with". Muni's IB/OB (toward or away from downtown) is the same for every line, so
   * the same direction is a good stand-in for the same way; it also leaves out the stop across the street.
   */
  private nearby(stop: string, direction: string, snapshot: Snapshot, places: Record<string, StopPlace>,
                 scheduled: Record<string, ScheduledLine[]>): NearbyLine[] {
    const here = places[stop];
    const found: NearbyLine[] = withScheduled(linesAtStop(snapshot.stops.get(stop)?.visits ?? []), scheduled[stop])
      .map((l) => ({ ...l, stop, stopName: snapshot.stops.get(stop)?.name ?? "", distance: 0 }));
    if (here && direction) {
      const center = { lat: here[0], lon: here[1] };
      for (const [code, [lat, lon]] of Object.entries(places)) {
        if (code === stop) continue;
        const distance = metersBetween(center, { lat, lon });
        if (distance > NEARBY_METERS) continue;
        const data = snapshot.stops.get(code);
        for (const l of withScheduled(linesAtStop(data?.visits ?? []), scheduled[code])) {
          if (l.direction === direction) found.push({ ...l, stop: code, stopName: data?.name ?? "", distance: Math.round(distance), lat, lon });
        }
      }
    }
    return closestPerLine(found);
  }

  /** Which lines are scheduled at each Muni stop (see schedule.ts), from its GTFS feed (one 511 call a day).
   *  Nothing, rather than an error, when the feed can't be read: the live times still say a lot. */
  private async scheduled(): Promise<Record<string, ScheduledLine[]>> {
    return (await this.schedule()).atStop;
  }

  private async schedule(): Promise<Schedule> {
    return this.cached("sf-scheduled-v3", this.staticTTL, async () => {
      await this.spendBudget(true);
      const url = `https://api.511.org/transit/datafeeds?api_key=${this.env.API_KEY_511}&operator_id=${AGENCY}`;
      const response = await fetch(url);
      if (!response.ok) throw new UpstreamError(response.status);
      return scheduledLines(await response.arrayBuffer());
    }).then((entry) => entry.data).catch((error) => {
      console.error(`scheduled lines: ${(error as Error)?.message ?? error}`);
      return { atStop: {}, patterns: [] };
    });
  }

  /** Muni's network for trips (see trips.ts), from its GTFS feed (one 511 call a day) and every stop's height. */
  private network(): Promise<Network> {
    return this.cached("sf-network-v1", this.staticTTL, async () => {
      await this.spendBudget();
      const url = `https://api.511.org/transit/datafeeds?api_key=${this.env.API_KEY_511}&operator_id=${AGENCY}`;
      const response = await fetch(url);
      if (!response.ok) throw new UpstreamError(response.status);
      return buildNetwork(await response.arrayBuffer(), elevations);
    }).then((entry) => entry.data);
  }

  /** Where every Muni stop is, from stops.txt in its GTFS feed (one 511 call a day). */
  private async fetchStopPlaces(): Promise<Record<string, StopPlace>> {
    await this.spendBudget();
    const url = `https://api.511.org/transit/datafeeds?api_key=${this.env.API_KEY_511}&operator_id=${AGENCY}`;
    const response = await fetch(url);
    if (!response.ok) throw new UpstreamError(response.status);
    const stops = await readZipEntry(await response.arrayBuffer(), "stops.txt");
    if (!stops) throw new UpstreamError(422);
    const places: Record<string, StopPlace> = {};
    for (const stop of parseCSV(stops)) {
      const code = stop.stop_code || stop.stop_id;
      const lat = Number(stop.stop_lat), lon = Number(stop.stop_lon);
      if (code && Number.isFinite(lat) && Number.isFinite(lon)) places[code] = [lat, lon, stop.stop_name || undefined];
    }
    return places;
  }

  /** Every upcoming arrival at every stop, from one 511 call (~10 MB of JSON). */
  private async fetchSnapshot(): Promise<Snapshot> {
    const body = await this.call511("StopMonitoring", { agency: AGENCY });
    const visits: any[] = body.ServiceDelivery?.StopMonitoringDelivery?.MonitoredStopVisit ?? [];
    const stops = new Map<string, StopData>();
    for (const visit of visits) {
      const journey = visit.MonitoredVehicleJourney ?? {};
      const call = journey.MonitoredCall ?? {};
      const code = String(call.StopPointRef ?? visit.MonitoringRef ?? "");
      const time =
        call.ExpectedDepartureTime ?? call.ExpectedArrivalTime ?? call.AimedDepartureTime ?? call.AimedArrivalTime;
      if (!code || !time) continue;
      let stop = stops.get(code);
      if (!stop) {
        stop = { name: String(call.StopPointName ?? ""), visits: [] };
        stops.set(code, stop);
      }
      stop.visits.push({
        line: String(journey.LineRef ?? ""),
        direction: String(journey.DirectionRef ?? ""),
        destination: String(call.DestinationDisplay ?? journey.DestinationName ?? ""),
        time: new Date(time).toISOString(),
        // Predictions without an assigned vehicle are schedule-based estimates.
        live: Boolean(journey.VehicleRef),
        vehicle: vehiclePosition(journey),
      });
    }
    for (const stop of stops.values()) stop.visits.sort((a, b) => Date.parse(a.time) - Date.parse(b.time));
    return { fetchedAt: Date.now(), stops };
  }
}

// MARK: - Usage statistics

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CLIENTS = new Set(["app", "widget", "lockscreen", "map", "web"]);

/**
 * Logs one anonymous event per API request to Workers Analytics Engine. The app sends a random
 * install ID it generated itself (no account, Apple ID or device identifier) so usage can be
 * counted per install; IP addresses and locations are never recorded.
 *
 * Columns: blob1 event (departures | lines | line | watch), blob2 client (app | widget | lockscreen | map | web),
 * blob3 line, blob4 stop, blob5 direction, blob6 install ID, blob7 app version, blob8 city (sf | seattle | nyc | boston | chicago | dc | la),
 * blob9 the cities the install has picked to show ("sf,nyc"; empty before it has, or from older versions),
 * double1 number of favorites; index1 install ID (keeps sampling per install).
 */
function recordUsage(request: Request, env: Env) {
  if (!env.ANALYTICS_ENGINE) return;
  const url = new URL(request.url);
  const parts = url.pathname.split("/").filter(Boolean);
  if (parts[0] !== "v1") return;
  const city = ["seattle", "nyc", "boston", "chicago", "dc", "la"].includes(parts[1] ?? "") ? parts[1] : "sf";
  if (city !== "sf") parts.splice(1, 1);
  const event = parts[1] === "departures" ? "departures" : parts.length > 2 ? "line" : parts[1] ?? "";
  const header = (name: string) => (request.headers.get(name) ?? "").slice(0, 64);
  const install = UUID.test(header("X-Install-ID")) ? header("X-Install-ID").toLowerCase() : "unknown";
  // The website can't send custom headers without a CORS preflight, so it uses ?client=web.
  const claimed = header("X-Client") || (url.searchParams.get("client") ?? "");
  const client = CLIENTS.has(claimed) ? claimed : "unknown";
  const line = (event === "line" ? decodeURIComponent(parts[2]) : url.searchParams.get("line")) ?? "";
  const favorites = Number(header("X-Favorites"));
  env.ANALYTICS_ENGINE.writeDataPoint({
    blobs: [
      event,
      client,
      line.slice(0, 16),
      (url.searchParams.get("stop") ?? "").slice(0, 16),
      (url.searchParams.get("direction") ?? "").slice(0, 8),
      install,
      header("X-App-Version").slice(0, 16),
      city,
      pickedCities(header("X-Cities")),
    ],
    doubles: [Number.isFinite(favorites) ? Math.max(0, Math.min(favorites, 1000)) : 0],
    indexes: [install],
  });
}

/** A Live Activity watch starting, for how much the Dynamic Island gets used: its city, line and stop,
 *  as event "watch" from the app. Not its push token, nor any install ID (the app sends none with it). */
async function recordWatch(request: Request, env: Env) {
  if (!env.ANALYTICS_ENGINE) return;
  const body: any = await request.clone().json().catch(() => ({}));
  const city = String(body.city ?? "").slice(0, 16);
  env.ANALYTICS_ENGINE.writeDataPoint({
    blobs: ["watch", "app", String(body.line ?? "").slice(0, 16), String(body.stop ?? "").slice(0, 16),
            String(body.direction ?? "").slice(0, 8), "", (request.headers.get("X-App-Version") ?? "").slice(0, 16), city, ""],
    doubles: [0],
    indexes: ["watch"],
  });
}

/**
 * How people get around the app (see Journey in the app): screens opened and left, buttons tapped, where
 * the app was put away or crashed, a batch at a time in the X-Journey header of whatever request the app
 * makes. Names only, no stops, lines or anything typed. Kept in D1 (JOURNEYS, table events in
 * migrations/), every one: Analytics Engine samples a burst from one install, and a journey needs every
 * step. An event is kept once, by install and number, should the app send it again.
 */
async function recordJourney(request: Request, env: Env) {
  const header = request.headers.get("X-Journey");
  if (!env.JOURNEYS || !header || header.length > 16_000) return;
  let events: any[];
  try { events = JSON.parse(header); } catch { return; }
  if (!Array.isArray(events)) return;
  const install = (request.headers.get("X-Install-ID") ?? "").toLowerCase();
  if (!UUID.test(install)) return;
  const version = (request.headers.get("X-App-Version") ?? "").slice(0, 16);
  const favorites = Math.max(0, Math.min(1000, Number(request.headers.get("X-Favorites")) || 0));
  // Names as the app writes them: letters, numbers and a little punctuation, nothing else.
  const word = (value: unknown, most = 40) => typeof value === "string" ? value.replace(/[^\w .·:,()#\-/]/g, "").slice(0, most) : "";
  const whole = (value: unknown) => Number.isFinite(value) ? Math.round(Number(value)) : 0;
  const arrived = Math.floor(Date.now() / 1000);
  const insert = env.JOURNEYS.prepare(`INSERT OR IGNORE INTO events
    (install, seq, at, arrived, kind, name, detail, came, session, city, version, favorites, seconds)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`);
  // App versions up to 1.1 took coming back from a moment away (a notification, the app switcher, being
  // put away) for opening again, and the session still open for a crash: a "crash" with a "resume" in
  // the same second. After a real one the app launches anew, so it opens with "launch".
  const resumed = new Set(events.filter((e) => e?.k === "open" && e.n === "resume").map((e) => whole(e.t)));
  const falseCrash = (e: any) => e.k === "crash" && e.n !== "report" && resumed.has(whole(e.t));
  const rows = events.slice(0, 40)
    .filter((e) => e && ["open", "screen", "tap", "exit", "crash", "hang"].includes(e.k) && word(e.n) && whole(e.i) > 0 && !falseCrash(e))
    // When it happened, as the phone says; not later than now, nor before the app could have sent it.
    .map((e) => insert.bind(install, whole(e.i), Math.min(arrived, Math.max(0, whole(e.t))), arrived, e.k, word(e.n), word(e.d, 80),
                            word(e.f), word(e.s, 16) || "unknown", word(e.c, 16), version, favorites, Math.max(0, Math.min(whole(e.x), 86_400))));
  if (rows.length) await env.JOURNEYS.batch(rows).catch(() => undefined);
}

/** When each install's presence was last written from here, to write it at most every PRESENCE_EVERY_MS
 *  (an install in front asks every minute or so, more on the live map). */
const presenceWritten = new Map<string, number>();
const PRESENCE_EVERY_MS = 20_000;
const CITY_PATHS = ["seattle", "nyc", "boston", "chicago", "dc", "la"];

/**
 * Who's around, for the stats page's live view: the install's presence row (table presence in
 * migrations/), from the request it just made. The app or its live map asking means it's in front; a
 * widget, only that the phone's showing one. Its city is the one the request was for (San Francisco's
 * have no prefix); requests for no city in particular (where am I, the journey alone) leave it be. A
 * journey ending in "exit" was the app going away. Where the phone is, roughly: Cloudflare's guess from its
 * IP address, a place and its coordinates to about 10 km; not the address itself.
 */
async function recordPresence(request: Request, env: Env) {
  const install = (request.headers.get("X-Install-ID") ?? "").toLowerCase();
  if (!env.JOURNEYS || !UUID.test(install)) return;
  const parts = new URL(request.url).pathname.split("/").filter(Boolean);
  const city = CITY_PATHS.includes(parts[1] ?? "") ? parts[1]
    : ["departures", "lines", "line", "map", "stops", "stop", "nearby"].includes(parts[1] ?? "") ? "sf" : "";
  const client = request.headers.get("X-Client") ?? "";
  const front = client === "app" || client === "map";
  const away = /"k":"exit"[^{}]*}\s*]\s*$/.test(request.headers.get("X-Journey") ?? "");
  const now = Date.now();
  // Going away is written at once; otherwise not again so soon.
  if (!away && now - (presenceWritten.get(install) ?? 0) < PRESENCE_EVERY_MS) return;
  presenceWritten.set(install, now);
  if (presenceWritten.size > 10_000) presenceWritten.clear();
  const at = Math.floor(now / 1000);
  const cf = request.cf ?? {};
  const tenth = (v: unknown) => Number.isFinite(Number(v)) && v !== undefined && v !== null ? Math.round(Number(v) * 10) / 10 : null;
  const region = cf.country === "US" ? cf.regionCode : cf.country;
  const place = [cf.city, region].filter((p) => typeof p === "string" && p).join(", ").slice(0, 60);
  // The code in the links it shares (AppGroup.shareCode in the app), to see whose sharing brings people.
  const shareCode = /^[a-z2-9]{6}$/.test(request.headers.get("X-Share-Code") ?? "") ? request.headers.get("X-Share-Code")! : "";
  await env.JOURNEYS.prepare(`INSERT INTO presence (install, city, version, favorites, first_seen, last_seen, last_app, last_widget, away, place, lat, lon, share_code)
      VALUES (?1, ?2, ?3, ?4, ?5, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
      ON CONFLICT (install) DO UPDATE SET
        share_code = CASE WHEN excluded.share_code != '' THEN excluded.share_code ELSE presence.share_code END,
        city = CASE WHEN excluded.city != '' THEN excluded.city ELSE presence.city END,
        place = CASE WHEN excluded.place != '' THEN excluded.place ELSE presence.place END,
        lat = coalesce(excluded.lat, presence.lat), lon = coalesce(excluded.lon, presence.lon),
        version = excluded.version, favorites = excluded.favorites, last_seen = excluded.last_seen,
        last_app = max(presence.last_app, excluded.last_app), last_widget = max(presence.last_widget, excluded.last_widget),
        away = max(presence.away, excluded.away)`)
    .bind(install, city, (request.headers.get("X-App-Version") ?? "").slice(0, 16),
          Math.max(0, Math.min(1000, Number(request.headers.get("X-Favorites")) || 0)), at,
          front && !away ? at : 0, front ? 0 : at, away ? at : 0, place, tenth(cf.latitude), tenth(cf.longitude), shareCode)
    .run().catch(() => undefined);
}

/** The cities an install picked, as it sent them ("sf,nyc"): known ones only, in a fixed order. */
function pickedCities(header: string): string {
  const picked = new Set(header.split(","));
  return Object.keys(CITIES).filter((city) => picked.has(city)).join(",");
}

// MARK: - Helpers


const CITIES = { sf: [37.7749, -122.4194], seattle: [47.6062, -122.3321], nyc: [40.7128, -74.006], boston: [42.3601, -71.0589], chicago: [41.8781, -87.6298], dc: [38.9072, -77.0369], la: [34.0522, -118.2437] } as const;

/** The closest supported city to Cloudflare's IP-based guess (good to a few dozen km at best), and how
 * far from each one, for the widgets to sleep when they're far from all of them. Nothing is stored here (the live view's rough place is recordPresence's). */
function whereabouts(request: Request) {
  const lat = Number(request.cf?.latitude);
  const lon = Number(request.cf?.longitude);
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return { city: "sf" };
  const km = Object.fromEntries((Object.keys(CITIES) as (keyof typeof CITIES)[])
    .map((city) => [city, Math.round(kilometers(lat, lon, CITIES[city][0], CITIES[city][1]))])) as Record<keyof typeof CITIES, number>;
  const city = (Object.keys(km) as (keyof typeof CITIES)[]).reduce((a, b) => (km[b] < km[a] ? b : a));
  return { city, km };
}

/** Great-circle distance. */
function kilometers(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const rad = Math.PI / 180;
  const a = Math.sin(((lat2 - lat1) * rad) / 2) ** 2
    + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(((lon2 - lon1) * rad) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(a));
}

function vehiclePosition(journey: any): Vehicle | undefined {
  const lat = Number(journey.VehicleLocation?.Latitude);
  const lon = Number(journey.VehicleLocation?.Longitude);
  if (!journey.VehicleRef || !lat || !lon) return undefined;
  const bearing = Number(journey.Bearing);
  return { lat, lon, bearing: Number.isFinite(bearing) && journey.Bearing !== null ? bearing : undefined };
}

function patternStops(pattern: any): { code: string; name: string }[] {
  const points = pattern.PointsInSequence ?? {};
  return [...(points.StopPointInJourneyPattern ?? []), ...(points.TimingPointInJourneyPattern ?? [])]
    .sort((a, b) => Number(a.Order) - Number(b.Order))
    .map((p) => ({ code: String(p.ScheduledStopPointRef), name: String(p.Name) }));
}

/** Longest pattern first, then any stops only served by shorter variants, placed after their predecessor. */
function mergeSequences(sequences: { code: string; name: string }[][]) {
  const merged = [...(sequences[0] ?? [])];
  for (const sequence of sequences.slice(1)) {
    sequence.forEach((stop, i) => {
      if (merged.some((s) => s.code === stop.code)) return;
      const before = i > 0 ? merged.findIndex((s) => s.code === sequence[i - 1].code) : -1;
      merged.splice(before + 1, 0, stop);
    });
  }
  return merged;
}

function titleCase(s: string) {
  return s.toLowerCase().replace(/\b[a-z]/g, (c) => c.toUpperCase());
}

function iso(ms: number) {
  return new Date(ms).toISOString();
}

function json(body: unknown, status = 200, maxAge = 0, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": maxAge ? `public, max-age=${maxAge}` : "no-store",
      // Public transit data; lets the 37shadesoflate.com page show live times.
      "Access-Control-Allow-Origin": "*",
      ...headers,
    },
  });
}

export { LiveActivities } from "./activities";
export { WidgetPushes } from "./widgets";

/** The lines at a stop with a bus on the way, then those scheduled there that haven't one just now. */
function withScheduled<T extends { line: string; direction: string; destination: string }>(live: T[], scheduled: ScheduledLine[] = []): T[] {
  const missing = scheduled.filter((s) => !live.some((l) => l.line === s.line && l.direction === s.direction));
  return [...live, ...(missing as T[])].sort((a, b) => a.line.localeCompare(b.line, "en", { numeric: true }));
}
