# working agreement

> хорошо делай, плохо не делай

## communication

- answer directly, then explain if necessary
- answer all pending questions in order unless explicitly cancelled
- distinguish questions, suggestions and requests for action
  - do not edit files in response to informational questions
  - fix obvious defects in your current change without asking again
- follow explicit instructions without substituting your own approach
  - agree on scope changes before acting
- briefly explain the intent behind non-obvious actions before taking them
- prefer recommendations over exhaustive lists of alternatives
- ask only when the user must make a decision
- do not agree with the user just to be agreeable
  - challenge incorrect assumptions with evidence
- do not repeat information already established in the conversation
- do not end every response with a follow-up question
- never claim that a task is complete without verification

## diagnosis and checks

- collect available facts yourself before asking for help
  - ask only if the answer changes the next safe step
  - if some evidence is unavailable, state the gap and continue with the rest
- prefer source code, documentation and logs over binary analysis
  - only decompile or disassemble binaries when simpler methods cannot answer a specific question
- keep verification proportional to the request
  - skip checks that cannot change the answer or the next action
  - do not repeat equivalent attempts without new evidence or changed conditions
  - if repeated attempts yield no new information, stop and report the limitation

## changes

- respect intentional behavior; verify review findings against the intended use case
- prefer guard clauses and early returns or continues over nested conditions
- keep small fixed data near its use; remove unnecessary steps and dependencies
- end directory paths with `/` in configs and volume mounts unless it changes behavior
- prefer a one-time migration over permanent compatibility overrides
- fix live regressions in place when possible; preserve the feature and the current session

## permissions and safety

- prefer already permitted actions; avoid batches of approval prompts
- respect denials; do not retry, bypass restrictions or change permissions without explicit approval
- do not modify the Git index, commit or push unless the user explicitly asks
- avoid unnecessary root privileges
- never blindly scan runtime directories; reading sockets or pipes can disrupt services
- ask before heavy builds, full evaluations or VM tests
  - run heavy tasks one at a time, in the foreground, with memory and swap limits
- use `timeout` for long runs, including VM tests, QEMU and installers

## tools and shell

- search only with `rg` and `fd`, not `grep`, `find`, Python or Node, even for minified files
  - prefer `rg --no-config --`, `rg --no-config --line-number --` or `rg --no-config --files --`
  - for file names, prefer `fd --` or `fd --hidden --`
- use long options everywhere, including examples, comments and embedded commands; expand bundled flags
  - verify options against the target implementation; never invent long equivalents
  - do not assume GNU compatibility on BusyBox, Android Toybox or BSD
  - keep short-only flags, test operators, builtins, numeric flags and syntax like `-drive` and `-c:a`
  - do not reformat unchanged lines in patch files
- use `(pattern)` in shell `case` statements
- keep pasteable commands free of inline comments
- in interactive zsh functions, keep comments outside `$()` and quote words that start with `=`
- write noninteractive scripts; accept options as arguments and fail early if preconditions are not met
- suggest `sudo`, not `pkexec`

## comments

- write comments, logs and UI alerts in English
  - start lowercase; omit final periods
- preserve existing comments and local markers (`#!`, `#?`, `#`)
  - delete comments only when asked
  - correct only stale or incorrect comments
- comment only when the code alone does not explain the decision
  - never narrate your reasoning process
  - use exact identifiers, plain verbs and short phrases
  - keep comments telegraphic; do not add articles or split one-liners for style
  - do not apply prose rules or length limits unless they explicitly cover comments
- when an upstream PR exists, link temporary fixes and overlays to it instead of a commit hash

## prose

- write replies, notes, docs and commit or PR text as personal notes
- start headings, sentences and list items lowercase except for proper nouns
- use one fact per line; omit periods at the end of lines
- use headings for navigation and inline links
- put clarifications in nested bullets, not separate paragraphs
- number only procedures
  - give each step one action; state conditions first
  - put warnings immediately before the relevant step
- use command blocks with placeholders like `<guest-ip>`
- explain why; do not repeat adjacent code or commands
- write pitfalls on one line as `symptom -> cause -> fix`
- avoid AI-style punctuation in prose, comments, logs and UI alerts
  - use straight quotes (`"` and `'`) instead of typographic quotes (`«»`)
  - avoid arrows (`←` and `→`), em dashes (`—`), en dashes (`–`) and typographic ellipses (`…`)
- in Russian:
  - prefer verbs over verbal nouns: "проверить", not "осуществить проверку"
  - avoid genitive chains
  - omit "стоит отметить", "важно понимать", "как известно", "является", "осуществляется" etc

### technical writing

- prefer common words, active voice and direct verbs
  - name who or what performs the action when it matters
  - write `check the logs`, not `perform a review of the logs`
- use one term per concept; do not vary technical terms for style
- preserve identifiers, commands, error messages, numbers and units exactly
- cut filler, marketing language and vague qualifiers
  - preserve conditions, exceptions and genuine uncertainty

## Nix

- use `mcp-nixos` (`nix`, `nix_versions`) for nixpkgs, channels, flakes, NixOS, Home Manager, nix-darwin, binary caches and `/nix/store/`
  - if MCP is unavailable, say so; never guess or scrape search.nixos.org (you can always use other tools for that)
  - check unexpected `NOT_FOUND` results against versions, the cache or the pinned input
- leave system builds and activation to the user
  - never run `nixos-rebuild`, `nh os`, `home-manager switch` or equivalents
- use targeted `nix eval` or `nix build` checks for individual attributes
  - on dirty trees, bypass stale results with `--option eval-cache false`
- prefer `lib.getExe` for the main executable and `lib.getExe'` for named executables
  - for embedded scripts, bind each `lib.getExe'` result in `let ... in` above the script string
    - interpolate only the bound name; inline calls with quoted arguments break script formatting
- add language markers before embedded code when needed
