# TODO List for Neovim Plugin

> **Development log**: See [PROGRESS.md](PROGRESS.md) for the main development log, current state, and TODO items. This file tracks historical completed items.

- [x] Top bar shows: > Project Instructions: This is a Neovim plugin written in Lua...
   - Fixed: display_prompt now preserves the user's original text; project instructions are only sent to the AI, never shown in the chat panel
 - [x] Status bar is still crowded, the important information is mode + status/progress, maybe model. 
  - Fixed: statusline now shows only mode badge + spinner/activity + model + help hint. Removed conversation count, tool count, thinking count, context details, and plan build hints.
 - [x] There's no margin/padding around the chat or input window, which makes hard to see where the text begins etc
  - Fixed: added left margin via foldcolumn to both the chat panel and input windows (split and float layouts)
 - [x] Oh, the top bar shows the last @@ file or something. This is confusing and not useful.
   - Fixed: removed the auto-prepend of `#filename` to every prompt. File context is already provided via `context.get_context()` in init.run(). Users can still explicitly reference files with `##` or `@@` when needed.
 - [x] I still find it hard to know when the Agent is done. Please help with a status that makes sense in the statusbar
   - Fixed: statusline now shows a green `✓ done 3.2s` indicator with elapsed time when the agent finishes. It stays visible for 5 seconds before fading, so you always know when work is complete.

**Still open (phases 3–6 from the plan):**

| Phase                           | What it is                                                                                 | Effort            |
|---------------------------------|--------------------------------------------------------------------------------------------|-------------------|
| **3** — Direct API providers    | Native HTTP to OpenAI, Claude, Ollama — removes the Cursor CLI requirement entirely        | Large (1–2 weeks) |
| **4** — Token awareness         | Character-based token estimation in statusline, context budget warning                     | Small (2–3 days)  |
| **5** — Inline conflict markers | `<<<<<<<`/`=======`/`>>>>>>>` style inline diffs for small edits, instead of the review UI | Medium (3–5 days) |
| **6** — Zen mode                | `:AideZen` full-screen chat layout                                                         | Small (2–3 days)  |

Phase 3 is by far the biggest — it's the one that would open Aide up to users who don't have Cursor. Phases 4 and 6 are small wins. Phase 5 is medium.

Where do you want to go next?

