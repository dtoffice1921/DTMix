import crypto from "node:crypto";
import { ImportedQuestionDraft, MixedQuestion, MixedVariant } from "./types";
import { detectPart, foldVietnamese } from "./wordImportService";

const OPTION_LABELS = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"];
const ASSERTION_LABELS = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"];
const LEADING_LABEL_REGEX = /^([A-Za-z])\s*[.):]/;

function shuffleArray<T>(items: T[]): T[] {
  const arr = [...items];
  for (let i = arr.length - 1; i > 0; i--) {
    const j = crypto.randomInt(0, i + 1);
    const tmp = arr[i];
    arr[i] = arr[j];
    arr[j] = tmp;
  }
  return arr;
}

export function partRank(part: string): number {
  const detected = detectPart(part)?.name;
  if (detected === "Phần I") return 1;
  if (detected === "Phần II") return 2;
  if (detected === "Phần III") return 3;
  if (detected === "Phần IV") return 4;

  const lower = foldVietnamese(part);
  if (/\b(?:iv|4)\b/.test(lower)) return 4;
  if (/\b(?:iii|3)\b/.test(lower)) return 3;
  if (/\b(?:ii|2)\b/.test(lower)) return 2;
  if (/\b(?:i|1)\b/.test(lower)) return 1;
  return 99;
}

export function optionLabel(value: string): string | null {
  const match = value.trim().match(LEADING_LABEL_REGEX);
  return match ? match[1].toUpperCase() : null;
}

export function assertionLabel(value: string): string | null {
  const match = value.trim().match(LEADING_LABEL_REGEX);
  return match ? match[1].toLowerCase() : null;
}

export function relabel(values: string[], labels: string[], separator: string): string[] {
  return values.map((value, index) => {
    const trimmed = value.trim();
    const content = trimmed.replace(/^[A-Za-z]\s*[.):]\s*/, "");
    const label = index < labels.length ? labels[index] : String(index + 1);
    return `${label}${separator}${content}`;
  });
}

function mixPart(drafts: ImportedQuestionDraft[], rule: number): MixedQuestion[] {
  let working: MixedQuestion[] = drafts.map((draft) => ({
    id: crypto.randomUUID(),
    sourceDraftID: draft.id,
    sourceNumber: draft.number,
    number: draft.number,
    part: draft.part,
    type: draft.type,
    stem: draft.stem,
    options: [...draft.options],
    assertions: [...draft.assertions],
    answerText: draft.answerText,
    sourceOptionIndices: draft.options.map((_, idx) => idx),
    sourceAssertionIndices: draft.assertions.map((_, idx) => idx),
    sourcePart: draft.sourcePart,
    sourceOrderInPart: draft.sourceOrderInPart,
    hasContentEdits: draft.hasContentEdits,
    hasStemEdits: draft.hasStemEdits,
  }));

  const shuffleQuestions = rule === 1 || rule === 3;
  const shuffleAnswers = rule === 2 || rule === 3;
  if (shuffleQuestions) {
    working = shuffleArray(working);
  }

  if (shuffleAnswers) {
    for (const q of working) {
      if (q.type === "multipleChoice") {
        const originalAnswer = q.answerText.trim().toUpperCase();
        let originalCorrectIndex = q.options.findIndex((opt) => optionLabel(opt) === originalAnswer);
        if (originalCorrectIndex === -1) {
          const fallbackIdx = OPTION_LABELS.indexOf(originalAnswer);
          if (fallbackIdx >= 0 && fallbackIdx < q.options.length) {
            originalCorrectIndex = fallbackIdx;
          }
        }

        const shuffledIndices = shuffleArray(q.sourceOptionIndices);
        const shuffled = shuffledIndices
          .filter((idx) => idx >= 0 && idx < q.options.length)
          .map((idx) => q.options[idx]);
        q.sourceOptionIndices = shuffledIndices;
        q.options = relabel(shuffled, OPTION_LABELS, ". ");

        if (originalCorrectIndex >= 0) {
          const newIndex = shuffledIndices.indexOf(originalCorrectIndex);
          if (newIndex >= 0 && newIndex < OPTION_LABELS.length) {
            q.answerText = OPTION_LABELS[newIndex];
          }
        }
      } else if (q.type === "trueFalse") {
        const originalAnswers = new Set(
          q.answerText
            .split(",")
            .map((s) => s.trim().toLowerCase())
            .filter(Boolean)
        );
        const originalCorrectIndices = new Set<number>();
        q.assertions.forEach((assertion, assIdx) => {
          const lbl = assertionLabel(assertion) ?? (assIdx < ASSERTION_LABELS.length ? ASSERTION_LABELS[assIdx] : "");
          if (originalAnswers.has(lbl)) {
            originalCorrectIndices.add(assIdx);
          }
        });

        const shuffledIndices = shuffleArray(q.sourceAssertionIndices);
        const shuffled = shuffledIndices
          .filter((idx) => idx >= 0 && idx < q.assertions.length)
          .map((idx) => q.assertions[idx]);
        q.sourceAssertionIndices = shuffledIndices;
        q.assertions = relabel(shuffled, ASSERTION_LABELS, ") ");

        q.answerText = shuffledIndices
          .map((origIdx, newIdx) =>
            originalCorrectIndices.has(origIdx) && newIdx < ASSERTION_LABELS.length
              ? ASSERTION_LABELS[newIdx]
              : null
          )
          .filter((x): x is string => x !== null)
          .join(", ");
      }
    }
  }

  return working.map((q, index) => ({
    ...q,
    number: index + 1,
  }));
}

export function makeVariants(
  drafts: ImportedQuestionDraft[],
  startCode: number,
  count: number,
  keepPartOrder: boolean,
  rules: Record<string, number>
): MixedVariant[] {
  if (count <= 0) return [];
  const grouped = new Map<string, ImportedQuestionDraft[]>();
  for (const draft of drafts) {
    const list = grouped.get(draft.part) ?? [];
    list.push(draft);
    grouped.set(draft.part, list);
  }
  const sortedParts = Array.from(grouped.keys()).sort((a, b) => partRank(a) - partRank(b));

  const variants: MixedVariant[] = [];
  for (let offset = 0; offset < count; offset++) {
    const parts = keepPartOrder ? sortedParts : shuffleArray(sortedParts);
    const questions = parts.flatMap((part) => {
      const source = grouped.get(part) ?? [];
      const rule = rules[part] ?? 0;
      return mixPart(source, rule);
    });
    variants.push({
      id: crypto.randomUUID(),
      code: startCode + offset,
      questions,
    });
  }
  return variants;
}

export { OPTION_LABELS, ASSERTION_LABELS };
