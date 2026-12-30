---
name: spec
description: Phase 1 of the Magento workflow - analyse a ticket (Jira, GitHub issue or pasted requirement) and write its technical plan into specs/<KEY>.md, the ticket's source of truth; set the risk level, then stop and tell the developer to review it and run /mage:implement to approve it. Also resumes a ticket from an existing spec.
argument-hint: <TICKET-KEY> [requirement text | issue URL | answers or feedback on the spec]
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh *) Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/classify-risk.sh *)
---

# Phase 1 — Spec for `$0`

Arguments: `$ARGUMENTS`
Scripts: `${CLAUDE_PLUGIN_ROOT}/scripts` (bash + jq).

Run **this phase only**. Phases are started only by the developer typing the command (the hooks record the typed
command as a phase grant; without it `ticket.sh` and the file guards refuse).
The spec file `specs/$0.md` (folder set by `spec.dir`) is the ticket's source of truth. With `spec.commit` = true (the default) it is
committed with the branch, so another session or another developer can resume from it; with `spec.commit` = false it stays on this
machine. Write every requirement, decision and plan detail into it, not only into chat.

## 1. Workspace
- If `.ai-workflow/current` is not `$0`, run: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh start $0 --title "<short title>"`.
  This creates `specs/$0.md` from the template, or keeps an existing one ("Resuming …").
- `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage spec in_progress`
- Read `specs/$0.md` in full. Three cases:
  - **New** (sections still hold `{placeholders}`): continue with step 2.
  - **Answers or feedback** in the arguments: record each answer in section 3 (Decisions) with who decided and the date, then revise
    only what the feedback affects. Don't start over. If implementation had already started, say that the spec changed and
    that the flow restarts from `/mage:implement $0` (later phases refuse to run until then).
  - **Resume** (no arguments, spec already written): summarise the spec's state and the Next command, and stop.
- If `.ai-workflow/$0/analysis.md` or `plan.md` exist from workflow version 1.1, use them as input and carry their content into the spec.

## 2. Get the requirement (record which source you used in the spec's `Source:` line)
- `ticketing.system` = **github** and `gh` is available → `gh issue view <number> --json title,body,labels,comments`.
- **jira** → use a connected Jira MCP tool only if it is listed in `data_policy.allowed_mcp_servers`. Otherwise ask the developer to paste the ticket text.
- **manual** / anything else → use the text in the arguments, or ask for it.
Put the original text in the spec's "Original ticket text" block. Never send code or ticket content to services that are not approved.
**Ticket type:** for a bug, keep and fill the spec's *Issue* section (the *Technical explanation* once the cause is confirmed). For any
other type, delete both bug-only sections.

## 3. Delegate to the `mage:magento-architect` agent
Pass it:
- the requirement and the current content of `specs/$0.md` (including section 3, Decisions);
- the instruction "produce the SPEC: sections 1–3 (with the bug sections for a bug), and section 4 (Technical plan) unless a blocking
  question is open; return the blocking questions as a separate list, each with 2–4 concrete answer options and the option you
  recommend; put non-blocking questions and follow-ups in section 5 (Pending)";
- the spec size to use (see "Spec size" below);
- the references dir `${CLAUDE_PLUGIN_ROOT}/skills/magento-standards/references/`;
- the project facts from the session summary (platform, PHP, frontend, custom module paths, business rules, compliance, `testing.commands`).

Remind it of these rules:
- use the least invasive extension point; never edit core or vendor code; use service contracts, DI, declarative schema and patches;
- section 4 must start with a `Risk level:` line, list every file path in backticks and number the implementation steps as `- [ ]` checkboxes;
- the test plan must fit the project's real test tooling.

### Spec size
The spec is as long as the ticket needs, not as long as the template. `spec.detail` decides:
- **`auto`** (default): a **short spec** when the change is small and low risk: at most about 5 files, no high-risk path, no schema,
  public API, checkout, payment or customer-data change. Otherwise the full template.
- **`full`**: always the full template.

A short spec keeps what the workflow reads and drops the rest:
- section 1: the requirement in 2–3 sentences, the original ticket text, the acceptance criteria;
- section 2: one "Affected areas" table and one line each for security and performance (with the reason when it is "none");
- section 3: the decisions table;
- section 4: `Risk level:` and `Risk reasons:`, the approach in a few lines (no alternatives table unless a real alternative was
  rejected), "Files likely to change", the numbered implementation steps, the test plan, "Out of scope", and one "Notes" list for
  database, backward compatibility, deployment and rollback that names only the ones that apply;
- sections 5 and 6 and the Progress log stay as they are.
Delete the template headings a short spec does not use; never leave a heading with "None" or placeholder text under it.
If `classify-risk.sh` (step 4) returns medium or high for a short spec, the spec is not small: have the architect complete the full template.

### Blocking questions are asked here, not left in the file
A blocking question is one the plan cannot be written without (a business rule, a scope choice, a conflicting requirement).
- When the architect returns blocking questions, **ask the developer now** with the AskUserQuestion tool: one question each, the
  architect's options as the choices, the recommended option first. Up to 4 questions per call; ask again for more.
- Record every answer in section 3 (Decisions): the question, `Blocking` yes, the answer, and "developer, <date>".
- Then send the architect the answers and have it write section 4 in the same run. Do not end the phase to wait for
  `/mage:spec $0 <answers>` when the developer can answer on the spot.
- Only when the developer cannot answer (they choose to ask the ticket owner, or the session cannot show questions) does the
  question stay open in section 3 and the phase stop at the checkpoint.
- Do not ask about things the code or the ticket already answers, and do not turn non-blocking questions into prompts: those go to
  section 5 (Pending).

## Project add-on steps
Run these after the main work above and before the phase is marked done (marking it done ends this phase's grant).
- If `.claude/mage/phases/spec.md` exists, read it and follow it. It may add steps; it never overrides company steps, checks or
  the STOP checkpoint. If it conflicts with a company rule, follow the company rule and tell the developer.
- Run each project skill listed for `spec` in `extensions.phase_skills` (shown as "project steps" by `ticket.sh status` and in the
  session summary), in the listed order, with the Skill tool.
- In the checkpoint, report which add-on steps and project skills ran, or "no project add-on steps".

## 4. Save and check
- Write the result into `specs/$0.md`. Keep the state block and the Progress log exactly as they are: only `ticket.sh` writes them.
- Check: every affected-area claim cites a path, the acceptance criteria are testable, and the security and performance parts are
  reasoned rather than boilerplate. Fix gaps by asking the architect a follow-up. Don't invent anything.
- **Blocking question still open** after asking the developer (section 3, `Blocking` = yes, no answer): leave section 4 untouched, including its
  `<!-- mage:plan-not-written -->` marker. Leave the phase `in_progress` and go to the checkpoint.
- **Otherwise:** the plan replaces section 4's placeholders, and the `<!-- mage:plan-not-written -->` marker is removed. Then:
  - `bash ${CLAUDE_PLUGIN_ROOT}/scripts/classify-risk.sh plan specs/$0.md`. The computed risk can only raise the declared risk. If it is
    higher, add the classifier reason to `Risk reasons:`. Never lower it.
  - For an architectural decision (a new integration pattern, a module boundary, a BC break), draft `.ai-workflow/$0/adr-draft.md` from
    `${CLAUDE_PLUGIN_ROOT}/templates/artifacts/adr.md`.
  - `bash ${CLAUDE_PLUGIN_ROOT}/scripts/ticket.sh stage spec done --note "risk=<level>"`

## 5. STOP — phase checkpoint
Do not start implementation. Keep the reply short:
1. **Summary** (≤ 8 lines): the restated requirement, affected modules, the approach, and the risk level with its reasons.
2. **Blocking questions the developer could not answer**, if any, and who has to answer each. The developer continues with
   `/mage:spec $0 <answers>`. Stop here when there are any. (Questions answered during this run are already in section 3.)
3. Otherwise end with exactly this message (fill in the key):

   > **The spec is ready: `specs/$0.md`.** Please review it: the acceptance criteria, the decisions, and the technical plan
   > (approach, database, backward compatibility, test plan).
   > - Changes needed? `/mage:spec $0 <your feedback>`
   > - **If you approve it, run `/mage:implement $0`.** Running that command is your approval: it locks the spec as it is
   >   then. If the spec changes afterwards, the later phases stop and the flow restarts from `/mage:implement $0`.

   For a high-risk spec, add one line: "High risk: have your tech lead review the spec before you run `/mage:implement`."
4. With `spec.commit` = true: offer to commit the spec (`docs($0): spec`) so the ticket can be resumed anywhere. If you are on a
   protected branch, propose a feature branch named per `git.branch_pattern` first. Wait for the developer's OK.
   With `spec.commit` = false: do not offer a commit; say that the spec stays on this machine.
