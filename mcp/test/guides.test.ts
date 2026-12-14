import { test, expect } from "vitest";
import { guideSections, guideText } from "../src/guides.ts";

const LANGS = ["e2", "starfall"] as const;

test("each language has a guide that starts with its essentials", () => {
  for (const lang of LANGS) {
    const sections = guideSections(lang);
    expect(sections.length, lang).toBeGreaterThan(4);
    expect(sections[0].title.toLowerCase(), lang).toContain("essentials");
  }
});

test("section titles are unique, so each can be asked for", () => {
  for (const lang of LANGS) {
    const titles = guideSections(lang).map((s) => s.title.toLowerCase());
    expect(new Set(titles).size, lang).toBe(titles.length);
  }
});

test("without a section, the guide gives the essentials and lists the other sections", () => {
  for (const lang of LANGS) {
    const r = guideText(lang);
    if (!r.ok) throw new Error(r.error);
    const [first, ...rest] = guideSections(lang);
    expect(r.text).toContain(first.body.trim().slice(0, 80));
    for (const s of rest) expect(r.text).toContain(s.title);
  }
});

test("a section is found by part of its title, ignoring case", () => {
  const [, second] = guideSections("e2");
  const r = guideText("e2", second.title.slice(0, 6).toUpperCase());
  if (!r.ok) throw new Error(r.error);
  expect(r.text).toContain(second.body.trim().slice(0, 80));
});

test("an unknown section is an error that lists the sections", () => {
  const r = guideText("starfall", "no such section here");
  expect(r.ok).toBe(false);
  if (r.ok) return;
  for (const s of guideSections("starfall")) expect(r.error).toContain(s.title);
});

test('section "all" gives the whole guide', () => {
  const r = guideText("e2", "all");
  if (!r.ok) throw new Error(r.error);
  for (const s of guideSections("e2")) expect(r.text).toContain(s.body.trim().slice(0, 80));
});

test("each section fits comfortably in one tool result", () => {
  for (const lang of LANGS) {
    for (const s of guideSections(lang)) expect(s.body.length, `${lang}: ${s.title}`).toBeLessThan(9000);
  }
});

test("the guides point to search_api for exact signatures", () => {
  for (const lang of LANGS) {
    expect(guideSections(lang)[0].body, lang).toContain("search_api");
  }
});
