// A shared stop's card as a PNG, for link previews in apps that fetch them from the page (WhatsApp,
// Signal, Slack…; Messages gets the app's own card). Like the app's ShareCard: the ride, the wait, a
// quip and where it came from, drawn as SVG and turned into a PNG by resvg, with Nunito standing in
// for SF Rounded. With a map (an Apple Maps snapshot, see mapkit.ts), the right half shows the route,
// the stop and the buses on their way, as the app's live map does, and the text moves to the left.

import { initWasm, Resvg } from "@resvg/resvg-wasm";
// @ts-ignore: wrangler hands these over as a compiled module and as bytes.
import resvgWasm from "@resvg/resvg-wasm/index_bg.wasm";
// @ts-ignore
import black from "./fonts/Nunito-Black.ttf";
// @ts-ignore
import semibold from "./fonts/Nunito-SemiBold.ttf";

const WIDTH = 1200;
const HEIGHT = 630;
/** The PNG's width; drawn at WIDTH × HEIGHT and scaled. */
export const OUTPUT_WIDTH = 800;

let ready: Promise<void> | undefined;

export interface Card {
  /** "37", "KLM": as on the app's badges. */
  badge: string;
  /** A round badge, as New York's subway and Muni Metro have (see `isRound` in worker.ts). */
  round?: boolean;
  /** The badges, in their colors (see `badgeParts` in worker.ts); `badge` in red without them. */
  parts?: BadgePart[];
  /** Each combined line's own badge, for the waits (see `lineBadge` in worker.ts). */
  lineBadges?: Record<string, BadgePart & { round: boolean }>;
  destination: string;
  stop: string;
  /** Minutes until the next few, the first one big; empty when none is coming. */
  minutes: number[];
  live: boolean;
  /** Which of `minutes` are express trains (New York's diamond 6, 7 and F). */
  express?: boolean[];
  /** Which line each of `minutes` is, for combined lines. */
  lines?: string[];
  quip: string;
  map?: CardMap;
  /** The first line's color, for its route and buses on the map ("#RRGGBB"); the app's red without one. */
  color?: string;
}

/** The map half: its picture (MAP_WIDTH × HEIGHT) and what goes on it, in its points. */
export interface CardMap {
  png: Uint8Array;
  route: { x: number; y: number }[][];
  stop: { x: number; y: number };
  buses: { x: number; y: number; label: string; live: boolean }[];
}

export const MAP_WIDTH = 600;

/** One badge: some of the lines, in their color ("#RRGGBB", the app's red without one). */
export interface BadgePart {
  label: string;
  color?: string;
  /** Black letters, on New York's yellow. */
  dark?: boolean;
  /** Round, or a rectangle; as the card's (`Card.round`) when not set. */
  round?: boolean;
  /** Los Angeles' busways, the G and J: a square rather than a circle. */
  square?: boolean;
}

/** A badge's background: a rectangle, a circle (or pill), a square, or for an express train a diamond, its points
 *  a little past where the circle's edge would be, as on the signs. */
function plate(x: number, y: number, width: number, height: number, shape: { round?: boolean; square?: boolean; diamond?: boolean }, fill: string): string {
  if (shape.diamond) {
    const cx = x + width / 2, cy = y + height / 2, r = height * 0.62;
    return `<polygon points="${cx},${cy - r} ${cx + r},${cy} ${cx},${cy + r} ${cx - r},${cy}" fill="${fill}"/>`;
  }
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${shape.round && !shape.square ? height / 2 : height * 0.16}" fill="${fill}"/>`;
}

/** The card's badges side by side from `x`, `height` tall with letters `size` big, in at most
 * `room` (the last cut short to fit): their SVG, and how wide they came out. */
function badges(card: Card, x: number, y: number, height: number, size: number, room: number): { svg: string; width: number } {
  const parts = card.parts?.length ? card.parts : [{ label: card.badge }];
  const gap = Math.round(height / 9);
  let at = x;
  const svg = parts.map((part) => {
    const left = room - (at - x);
    if (left < height) return "";
    const round = part.round ?? card.round;
    const label = fit(part.label, size, left - height * 0.45, true);
    const width = Math.min(left, Math.max(round ? height : 0, Math.round(textWidth(label, size, true) + height * (round ? 0.37 : 0.47))));
    // A single line's badge says when the next one is an express.
    const diamond = Boolean(round && parts.length === 1 && card.express?.[0]);
    const drawn = `${plate(at, y, width, height, { round, square: part.square, diamond }, part.color ?? red)}
  <text x="${at + width / 2}" y="${y + height * 0.75}" font-size="${size}" font-weight="900" fill="${part.dark ? "#000" : "#fff"}" text-anchor="middle">${escape(label)}</text>`;
    at += width + gap;
    return drawn;
  }).join("\n  ");
  return { svg, width: at - gap - x };
}

export async function renderCard(card: Card): Promise<Uint8Array> {
  ready ??= initWasm(resvgWasm as WebAssembly.Module);
  await ready;
  const resvg = new Resvg(svg(card), {
    font: { fontBuffers: [new Uint8Array(black), new Uint8Array(semibold)], defaultFontFamily: "Nunito", loadSystemFonts: false },
    // 800 wide rather than 1200: with a map, a full-size PNG gets past the 300 KB or so that some apps
    // (WhatsApp) take for a preview.
    fitTo: { mode: "width", value: OUTPUT_WIDTH },
  });
  return resvg.render().asPng();
}

function svg(card: Card): string {
  return card.map ? withMap(card, card.map) : textOnly(card);
}

const red = "#bf1a26";
const muted = "rgba(255,255,255,0.6)";
const background = `<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#141729"/><stop offset="1" stop-color="#33142a"/></linearGradient></defs>
  <rect width="${WIDTH}" height="${HEIGHT}" fill="url(#bg)"/>`;

/** What follows the first wait: "then 12 · 19 min", or "the K, then L 4 · M 9 min". */
/** `thenLine`, with each line drawn as its badge, as the app does: "the [A], then [C] 9 · [E] 12
 * min". Text and badges in a row from `x`, cut off (with an ellipsis) at `room`. */
function thenRow(card: Card, x: number, y: number, size: number, room: number): string {
  if (!card.lines && !card.express?.slice(1, 3).some(Boolean)) {
    const text = thenLine(card);
    return text ? `<text x="${x}" y="${y}" font-size="${size}" font-weight="600" fill="${muted}">${escape(fit(text, size, room, false))}</text>` : "";
  }
  const [first, ...later] = card.minutes;
  // A single line's waits have a badge only for the express ones.
  const single = !card.lines;
  const pieces: (string | { line: string; express?: boolean })[] = [];
  if (first !== undefined && card.lines) pieces.push("the ", { line: card.lines[0], express: card.express?.[0] });
  if (later.length) {
    pieces.push(first !== undefined && !single ? ", then " : "then ");
    later.slice(0, 2).forEach((m, i) => pieces.push(...(i ? [" · "] : []),
      ...(single && !card.express?.[i + 1] ? [] : [{ line: card.lines?.[i + 1] ?? card.badge, express: card.express?.[i + 1] }, " "]), String(m)));
    pieces.push(" min");
  }
  let at = x;
  const out: string[] = [];
  const height = Math.round(size * 1.05);
  for (const piece of pieces) {
    if (at - x > room) break;
    if (typeof piece === "string") {
      out.push(`<text x="${at}" y="${y}" font-size="${size}" font-weight="600" fill="${muted}" xml:space="preserve">${escape(piece)}</text>`);
      at += textWidth(piece, size, false);
    } else {
      const badge = card.lineBadges?.[piece.line] ?? (single ? card.parts?.[0] : undefined) ?? { label: piece.line, round: false };
      const label = badge.label, small = Math.round(size * 0.72);
      const width = Math.max(badge.round ? height : 0, Math.round(textWidth(label, small, true) + height * (badge.round ? 0.4 : 0.5)));
      const top = y - size * 0.82;
      out.push(plate(at, top, width, height, { round: badge.round, square: badge.square, diamond: piece.express }, badge.color ?? red),
        `<text x="${at + width / 2}" y="${top + height * 0.73}" font-size="${small}" font-weight="900" fill="${badge.dark ? "#000" : "#fff"}" text-anchor="middle">${escape(label)}</text>`);
      at += width;
    }
  }
  return out.join("\n  ");
}

function thenLine(card: Card): string {
  const [first, ...later] = card.minutes;
  const then = later.slice(0, 2).map((m, i) => (card.lines ? `${card.lines[i + 1]} ` : "") + m).join(" · ");
  return [card.lines && first !== undefined ? `the ${card.lines[0]}` : "", then ? `then ${then} min` : ""].filter(Boolean).join(", ");
}

function wait(card: Card, size: number, x: number, y: number): string {
  const first = card.minutes[0];
  const text = first === undefined ? "??" : first === 0 ? "now" : String(first);
  return `<text x="${x}" y="${y}" font-size="${size}" font-weight="900" fill="${card.live && first !== undefined ? "#4cd964" : muted}">${escape(text)}${first ? `<tspan font-size="${Math.round(size / 3)}" dx="${Math.round(size / 10)}">min</tspan>` : ""}</text>`;
}

function footer(x: number, y: number, size: number): string {
  return `<rect x="${x}" y="${y - size * 1.1}" width="${size * 2.2}" height="${size * 1.5}" rx="${size * 0.3}" fill="${red}"/>
  <text x="${x + size * 1.1}" y="${y}" font-size="${size}" font-weight="900" fill="#fff" text-anchor="middle">37</text>
  <text x="${x + size * 2.8}" y="${y}" font-size="${size * 1.15}" font-weight="900" fill="#fff">37 Shades of Late</text>`;
}

/** The text on the left, the map on the right. */
function withMap(card: Card, map: CardMap): string {
  const left = 64, width = WIDTH - MAP_WIDTH - left - 40, mapLeft = WIDTH - MAP_WIDTH;
  const badge = badges(card, left, 56, 76, 52, width);
  const quip = wrap(`“${card.quip}”`, 30, width, 2);
  const at = (p: { x: number; y: number }) => `${(mapLeft + p.x).toFixed(1)},${p.y.toFixed(1)}`;
  // In the line's color, as the app draws its route and buses.
  const line = card.color ?? red;
  const route = map.route.filter((points) => points.length > 1)
    .map((points) => `<polyline points="${points.map(at).join(" ")}" fill="none" stroke="${line}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>`).join("\n    ");
  const buses = map.buses.map((bus) => `<circle cx="${mapLeft + bus.x}" cy="${bus.y}" r="27" fill="#1c1c1e" stroke="${line}" stroke-width="4"/>
    <text x="${mapLeft + bus.x}" y="${bus.y + (bus.label.length > 2 ? 7 : 9)}" font-size="${bus.label.length > 2 ? 18 : 25}" font-weight="900" fill="${bus.live ? "#4cd964" : "#fff"}" text-anchor="middle">${escape(bus.label)}</text>`).join("\n    ");
  return `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${WIDTH}" height="${HEIGHT}" viewBox="0 0 ${WIDTH} ${HEIGHT}">
  ${background}
  <clipPath id="map"><rect x="${mapLeft}" y="0" width="${MAP_WIDTH}" height="${HEIGHT}"/></clipPath>
  <g clip-path="url(#map)">
    <image x="${mapLeft}" y="0" width="${MAP_WIDTH}" height="${HEIGHT}" xlink:href="data:image/png;base64,${base64(map.png)}"/>
    ${route}
    ${stopMarker(mapLeft + map.stop.x, map.stop.y)}
    ${buses}
  </g>
  ${badge.svg}
  <text x="${left}" y="192" font-size="38" font-weight="900" fill="#fff">${escape(fit(`To ${card.destination}`, 38, width, true))}</text>
  <text x="${left}" y="234" font-size="28" font-weight="600" fill="${muted}">${escape(fit(card.stop, 28, width, false))}</text>
  ${wait(card, 150, left - 4, 392)}
  ${thenRow(card, left, 442, 28, width)}
  ${quip.map((line, i) => `<text x="${left}" y="${494 + i * 36}" font-size="30" font-weight="600" fill="#fff">${escape(line)}</text>`).join("\n  ")}
  ${footer(left, 604, 20)}
</svg>`;
}

/** Without a map: the text across the whole card. */
function textOnly(card: Card): string {
  const left = 72;
  const badge = badges(card, left, 64, 92, 64, 520);
  const textLeft = left + badge.width + 28;
  const room = WIDTH - textLeft - 72;
  const quip = fit(`“${card.quip}”`, 40, WIDTH - left * 2, false);
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${WIDTH}" height="${HEIGHT}" viewBox="0 0 ${WIDTH} ${HEIGHT}">
  ${background}
  ${badge.svg}
  <text x="${textLeft}" y="104" font-size="44" font-weight="900" fill="#fff">${escape(fit(`To ${card.destination}`, 44, room, true))}</text>
  <text x="${textLeft}" y="150" font-size="32" font-weight="600" fill="${muted}">${escape(fit(card.stop, 32, room, false))}</text>
  ${wait(card, 190, left, 380)}
  ${thenRow(card, left, 440, 36, WIDTH - left * 2)}
  <text x="${left}" y="508" font-size="40" font-weight="600" fill="#fff">${escape(quip)}</text>
  ${footer(left, HEIGHT - 56, 26)}
  <text x="${left + 360}" y="${HEIGHT - 56}" font-size="26" font-weight="600" fill="${muted}">37shadesoflate.com</text>
</svg>`;
}

/** Roughly how wide Nunito sets `text` at `size`; there's no measuring before resvg draws it. */
function textWidth(text: string, size: number, heavy: boolean): number {
  let em = 0;
  for (const c of text) em += /[il.,·:;'’!|]/.test(c) ? 0.28 : /[mwMW]/.test(c) ? 0.86 : /[A-Z0-9]/.test(c) ? 0.66 : c === " " ? 0.26 : 0.56;
  return em * size * (heavy ? 0.96 : 1);
}

/** `text`, cut short with an ellipsis to fit `width`. */
function fit(text: string, size: number, width: number, heavy: boolean): string {
  if (textWidth(text, size, heavy) <= width) return text;
  let cut = text;
  while (cut.length > 1 && textWidth(cut + "…", size, heavy) > width) cut = cut.slice(0, -1);
  return cut.trimEnd() + "…";
}

/** `text` in up to `most` lines that fit `width`, the last one cut short if need be. */
function wrap(text: string, size: number, width: number, most: number): string[] {
  const lines: string[] = [];
  for (const word of text.split(" ")) {
    const last = lines[lines.length - 1];
    if (last !== undefined && textWidth(`${last} ${word}`, size, false) <= width) lines[lines.length - 1] = `${last} ${word}`;
    else lines.push(word);
  }
  return lines.length <= most ? lines : [...lines.slice(0, most - 1), fit(lines.slice(most - 1).join(" "), size, width, false)];
}

function base64(bytes: Uint8Array): string {
  let text = "";
  for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(text);
}

function escape(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

/**
 * The stop as the app marks it on its map: a blue balloon, its point on the stop, with a person waving the bus
 * down in it (the app's figure.wave, drawn here; the shared-stop page draws the same one).
 */
function stopMarker(x: number, y: number): string {
  const r = 26, top = y - 74;
  return `<g transform="translate(${x.toFixed(1)},${top.toFixed(1)})">
      <path d="M0 74 C-6 62 -${r} 50 -${r} 30 A${r} ${r} 0 1 1 ${r} 30 C${r} 50 6 62 0 74 Z" fill="#0a84ff" stroke="#fff" stroke-width="3"/>
      <g transform="translate(-21.2,13.7) scale(1.45)" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">
        <circle cx="10" cy="4.2" r="2.3" fill="#fff" stroke="none"/>
        <path d="M10 8.2v7.3M10 15.5l-3 6M10 15.5l3 6M10 9.6l-3.6 3.8M10 9.6l4.2-1.6 1.6-4.6"/>
        <path d="M18.6 2.6c1 .8 1.6 2 1.6 3.3M20.4 1c1.5 1.2 2.4 3 2.4 4.9" stroke-width="1.6"/>
      </g>
    </g>`;
}
