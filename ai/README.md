# Using JankProof with an AI assistant

Files that help an AI coding assistant use JankProof correctly in **your** Flutter app: find slow frames, change the code behind `JankProof.isAfter`, and report only what `prove` measured.

| File | What to do with it |
| :--- | :--- |
| [`../packages/jankproof_mcp/README.md`](../packages/jankproof_mcp/README.md) | Start here: add `jankproof_mcp` and register the MCP server with Claude Code, VS Code Copilot, Cursor, Gemini CLI or any MCP client. |
| [`skills/jankproof/SKILL.md`](skills/jankproof/SKILL.md) | A Claude Code skill. Copy the `skills/jankproof/` folder into your project as `.claude/skills/jankproof/` (or into `~/.claude/skills/jankproof/` for all your projects). Claude Code then follows the JankProof workflow whenever you mention jank or slow frames. |
| [`AGENTS-snippet.md`](AGENTS-snippet.md) | A short block to paste into your project's `AGENTS.md`, `CLAUDE.md`, Cursor rules or Copilot instructions. Works with any assistant. |
| [`../llms.txt`](../llms.txt) | A link index of the JankProof docs for tools that read `llms.txt`. |

Copy the skill from a terminal at your project root (after downloading or cloning this repository next to it):

```bash
mkdir -p .claude/skills
cp -r ../jankproof/ai/skills/jankproof .claude/skills/
```

The MCP server also sends its workflow to the assistant when it connects, so the skill and the snippet are extra reminders, not requirements.

Working on JankProof itself instead? See [`../AGENTS.md`](../AGENTS.md) and [`../CONTRIBUTING.md`](../CONTRIBUTING.md).
