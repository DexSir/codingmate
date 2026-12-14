// The language guides in mcp/guides/: how Expression 2 and Starfall code is written, and the
// mistakes that look right but fail in the game. Served by the language_guide tool, a section
// at a time. Exact function signatures come from search_api instead, which asks the game.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

export type GuideLang = "e2" | "starfall";
export type Section = { title: string; body: string };
type Guide = { intro: string; sections: Section[]; text: string };
export type GuideResult = { ok: true; text: string } | { ok: false; error: string };

const FILES: Record<GuideLang, string> = { e2: "e2.md", starfall: "starfall.md" };
const cache = new Map<GuideLang, Guide>();

/** Splits a guide at its "## " headings, ignoring lines inside ``` code blocks. */
function parse(text: string): Guide {
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  const intro: string[] = [];
  const sections: { title: string; lines: string[] }[] = [];
  let inCode = false;
  for (const line of lines) {
    if (line.startsWith("```")) inCode = !inCode;
    if (!inCode && line.startsWith("## ")) {
      sections.push({ title: line.slice(3).trim(), lines: [] });
    } else if (sections.length > 0) {
      sections[sections.length - 1].lines.push(line);
    } else {
      intro.push(line);
    }
  }
  return {
    intro: intro.join("\n").trim(),
    sections: sections.map((s) => ({ title: s.title, body: s.lines.join("\n").trim() })),
    text: text.trim(),
  };
}

function load(lang: GuideLang): Guide {
  let g = cache.get(lang);
  if (!g) {
    g = parse(readFileSync(fileURLToPath(new URL(`../guides/${FILES[lang]}`, import.meta.url)), "utf8"));
    cache.set(lang, g);
  }
  return g;
}

export function guideSections(lang: GuideLang): Section[] {
  return load(lang).sections;
}

const sectionList = (g: Guide) => g.sections.map((s) => `- ${s.title}`).join("\n");

/**
 * The guide's essentials and a list of its other sections (no section), the whole guide
 * ("all"), or the first section whose title contains `section`, ignoring case.
 */
export function guideText(lang: GuideLang, section?: string): GuideResult {
  const g = load(lang);
  const want = section?.trim().toLowerCase();
  if (!want) {
    const [first, ...rest] = g.sections;
    const others = rest.map((s) => `- ${s.title}`).join("\n");
    return {
      ok: true,
      text: `${g.intro}\n\n## ${first.title}\n\n${first.body}\n\n---\nMore sections (ask language_guide with section set to part of a title, or "all"):\n${others}`,
    };
  }
  if (want === "all") return { ok: true, text: g.text };
  const found = g.sections.find((s) => s.title.toLowerCase().includes(want));
  if (!found) return { ok: false, error: `No section matching "${section}" in the ${lang} guide. Sections:\n${sectionList(g)}` };
  return { ok: true, text: `## ${found.title}\n\n${found.body}` };
}
