# HearZork instructions for Codex

## Shared rules

Read `../awohl-ai/AGENTS.md` and `../awohl-ai/preferences.md` when available.
Use `../ai-skills/README.md` to find the shared skills.

- Keep the configured Git author and committer.
- For each new commit with Codex contributions, add the trailer below once.
  Leave a blank line before the trailers.

  ```text
  Co-authored-by: Codex <267193182+codex@users.noreply.github.com>
  ```

- Prefer new stable releases and open requirements. Test compatibility.
- Use the Simplified Technical English skill for all English text.
  Read `../ai-skills/skills/simplified-technical-english/SKILL.md` once per conversation.
  Apply the tiers in Part 2. Preserve commands, paths, URLs and quotations.
- Run `python3 ../ai-skills/tools/ste_check.py --tier B FILE` for descriptions.
  Use tier A for procedures. Review each result in context.
- Keep the README within 150 lines. Put details in `docs/`.
- Use lists in terminal output. Avoid tables and borders in the terminal.
- Repeat the name of the item when a pronoun could refer to an earlier sentence.

## Development

- Use `project.yml` as the source for the Xcode project.
  Run `xcodegen generate` after changes to targets or files.
  Include the generated project changes.
- See [Development](docs/development.md) for the build and test commands.
  Run the relevant tests before you report results.
- Use local ZWalker stories and Zorkie builds for interpreter checks.
  Keep optional story files outside the app and the repository.
- Keep speech recognition on the device. Keep one active voice turn.
  Start recognition before the tone. Wait for playback to finish before recognition.
- Test line input, single keys, silence, cancellation and return to the library.
  Report device checks separately from simulator tests.
  See [Voice play](docs/voice-play.md) for the device procedure.
