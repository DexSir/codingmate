// How long the in-game typing animation should take for a given amount of text.
// Spec: about 1.5–6 s whatever the length; short snippets at a natural minimum
// speed (40 chars/s) instead of instantly.
export function typingDurationMs(chars: number, animate: boolean): number {
  if (!animate || chars <= 0) return 0;
  const floor = Math.min(1500, chars * 25);
  return Math.min(6000, Math.max(chars * 4, floor));
}
