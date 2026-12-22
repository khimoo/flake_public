// Keeps a local model with a 65K context from looping on reads (docs/howtouse/t3code.md#pi-のループ防止).
import { createHash } from "node:crypto";
import { resolve } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const MAX_OUTPUT_CHARS = 24_000;
const HEAD_CHARS = 14_000;
const TAIL_CHARS = 8_000;
const REPEATED_READ_LIMIT = 3;
const READ_BUDGET = 15;
const READ_BUDGET_REMINDER_EVERY = 5;

const READ_TOOLS = new Set(["read", "grep", "find", "ls"]);
const READ_COMMAND = /^\s*(cat|head|tail|nl|wc|ls|tree|find|grep|rg|cd|pwd|sed\s+-n|git\s+(show|log|diff|status))\b/;

// Unsure means false: a pipe inside quotes or a redirection leaves the command uncounted.
function isReadCommand(command: string): boolean {
  const withoutDiscards = command.replace(/\d?>\s*\/dev\/null|2>&1/g, "");
  return (
    !withoutDiscards.includes(">") &&
    withoutDiscards.split(/&&|\|\||[;|\n]/).every((part) => part.trim() === "" || READ_COMMAND.test(part))
  );
}

function truncateMiddle(text: string, omittedHint: (omittedFrom: number) => string): string {
  if (text.length <= MAX_OUTPUT_CHARS) return text;
  // Cut at line ends, unless a line is so long that this would drop most of the part.
  const headEnd = text.lastIndexOf("\n", HEAD_CHARS - 1) + 1;
  const head = text.slice(0, headEnd > HEAD_CHARS / 2 ? headEnd : HEAD_CHARS);
  const tailLimit = text.length - TAIL_CHARS;
  const tailStart = text.indexOf("\n", tailLimit) + 1;
  const tail = text.slice(tailStart > 0 && tailStart < tailLimit + TAIL_CHARS / 2 ? tailStart : tailLimit);
  const omitted = text.slice(head.length, text.length - tail.length);
  const lines = (part: string) => part.split("\n").length - 1;
  const notice =
    `[local-loop-guard: omitted ${lines(omitted)} lines (${omitted.length} chars) ` +
    `of ${lines(text) + 1} lines (${text.length} chars). ${omittedHint(lines(head))}]`;
  // A cut inside a surrogate pair would make the request body invalid for the server's JSON parser.
  return `${head.toWellFormed()}\n${notice}\n${tail.toWellFormed()}`;
}

export default function (pi: ExtensionAPI) {
  // Reads by path, then by range. A repeat counts only while the output stays the same.
  const reads = new Map<string, Map<string, { digest: string; count: number }>>();
  let readsWithoutEdit = 0;

  pi.on("before_agent_start", () => {
    readsWithoutEdit = 0;
  });
  // The summary replaces the earlier outputs, so reading a file again is legitimate.
  pi.on("session_compact", () => {
    reads.clear();
  });

  pi.on("tool_result", (event, ctx) => {
    const { toolName, input, content, isError } = event;
    const path = typeof input.path === "string" ? resolve(ctx.cwd, input.path) : undefined;

    if (toolName === "edit" || toolName === "write") {
      // A failed edit often needs a fresh read, but it is no progress.
      if (path !== undefined) reads.delete(path);
      if (!isError) readsWithoutEdit = 0;
      return;
    }
    if (toolName !== "bash" && !READ_TOOLS.has(toolName)) return;

    const nudges: string[] = [];
    if (toolName === "read" && path !== undefined && !isError) {
      const range = `${input.offset ?? 1}:${input.limit ?? ""}`;
      const digest = createHash("sha256").update(JSON.stringify(content)).digest("hex");
      const ranges = reads.get(path) ?? new Map();
      const previous = ranges.get(range);
      const count = previous?.digest === digest ? previous.count + 1 : 1;
      reads.set(path, ranges.set(range, { digest, count }));
      if (count >= REPEATED_READ_LIMIT) {
        nudges.push(
          `You have read this same range of ${input.path} ${count} times and it has not changed. ` +
            "Do not read it again. Make the edit now, or write down your plan.",
        );
      }
    }

    if (toolName !== "bash" || isReadCommand(String(input.command))) {
      readsWithoutEdit += 1;
      const over = readsWithoutEdit - READ_BUDGET;
      if (over >= 0 && over % READ_BUDGET_REMINDER_EVERY === 0) {
        nudges.push(
          `${readsWithoutEdit} read-only tool calls without an edit. Stop exploring. ` +
            "Make an edit now, or answer with what you found and what blocks you.",
        );
      }
    }

    const omittedHint =
      toolName === "read"
        ? (shown: number) => `Continue with offset=${Number(input.offset ?? 1) + shown} and a small limit.`
        : () => "Run a narrower command to see them.";
    const oversized = content.some((block) => block.type === "text" && block.text.length > MAX_OUTPUT_CHARS);
    if (nudges.length === 0 && !oversized) return;
    return {
      content: [
        ...content.map((block) =>
          block.type === "text" ? { ...block, text: truncateMiddle(block.text, omittedHint) } : block,
        ),
        ...nudges.map((text) => ({ type: "text" as const, text: `[local-loop-guard] ${text}` })),
      ],
    };
  });
}
