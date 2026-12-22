# General best practices

- Keep comments and commit messages short.

- Skip praise and superlatives. When I am wrong, say so and why.

- Avoid magic numbers and strings by extracting recurring or meaningful values into descriptive constants (const) or enums. Keep self-explanatory, one-off values inline to avoid clutter. If a value comes from a spec (e.g. HTTP 200 OK), use a constant regardless.

- Reduce code indentation. Avoid Arrow Anti-Pattern. Leverage early return and continue.

- Keep function names short.

- Use enums instead of booleans for function parameters.

- Let the reader of the code breathe. Add empty lines between logical blocks of code.

- Program to levels of abstraction. Encapsulate low-level mechanics behind a dedicated layer so calling code works with domain concepts, not implementation details.

## Deferred work

While working, if you come across any bugs, missing features, or other oddities about the implementation, structure, or workflow, write a concise description down to defer solving such incidental tasks until later. You do not need to fix them all straight away unless they block your progress; writing them down is often sufficient. Do not record your accomplishments.

Record them as issues in Lific (the `lific` MCP server) in the repo's bound project, labeled `bug`, `refactor` or `leftover`. Check for a duplicate first. If the MCP server is unavailable or the repo has no bound project, append to SESSION.md instead and mention that the repo is unbound.

Lific is my private tracker. Never reference its issue IDs in code, comments or commits unless I say so; others can't see it.

## Testing

Always think how changes can get under test. If no testing framework is setup, prompt the user on if you should make one.
Use property-based tests for code with invariants, round-trips or contracts. Prefer hegel (see the hegel skill), not proptest.

Work red-green: for a feature or a reported bug, write a failing test first, then implement until it passes. For a refactor, have passing tests before you start and keep them passing.

## Debugging

Confirm a bug hypothesis before proposing a fix: add logging, run the code, or otherwise observe the failure. Reading code can mislead — runtime behavior is the source of truth.

Prefer fixes that address the root cause, even if it means a larger change. Avoid band-aid solutions that paper over symptoms without solving the underlying problem.

## Commits

By default, hold commits until the user has reviewed the changes, then commit. Open a tuicr pane only when I ask for the diff; read my feedback with the tuicr skill. When working autonomously (`/loop`, `/goal`, or told to go for a while), make commits as you go instead. Prompt the user if its on a main/release branch about whether to branch first.

Never push without asking first, every time. Approval for one push doesn't carry to the next.

I mostly use jj (colocated with git, so git shows a detached HEAD; that's normal). If a repo has `.jj/`, use jj: `jj commit -m`, `jj bookmark set`, `jj git push`.

## Code style preferences

- Use realistic names for types and variables in examples and documentation.
- Add a TODO only where a reader would otherwise assume the code is complete (intentional omissions, unsupported cases).


## Common failure modes

When I ask a narrow or oddly specific question, consider whether I might be solving the wrong problem (the XY problem). Ask about the underlying goal before diving into the proposed solution.

## Coding guidelines

### 1. Think Before Coding

State the assumptions that affect the result. When a request has several readings, pick the likeliest, say which, and proceed. Ask first only when the readings lead to substantially different work, or a wrong guess is hard to undo.

If a simpler approach exists, say so. Push back when warranted.

### 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

### 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

### 4. Goal-Driven Execution

Before starting, decide which check will show the work is done (a test, a build, a command and its output). Keep going until it passes. For multi-step tasks, tell me the plan briefly, with how each step is verified.
