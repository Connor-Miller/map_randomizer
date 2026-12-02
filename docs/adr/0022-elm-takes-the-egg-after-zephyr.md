# 0022 — PROF. ELM takes the MYSTERY EGG after the ZEPHYRBADGE

Date: 2026-12-01 · Status: accepted

## Context

ElmsLab.asm (ProfElmScript, ElmCheckGotEggAgain) checks ENGINE_ZEPHYRBADGE
before it checks the egg: with the badge, Elm only says his aide has an egg
for you, and the MYSTERY EGG is never handed in. In vanilla the egg always
reaches Elm before Falkner. With shuffled doors Falkner can come first. The
hand-in (ElmAfterTheftScript) is what clears Route 30's battle demo
(EVENT_ROUTE_30_BATTLE), starts the aide's Poke Balls and the Route 29
tutorial, so without it the AI run on johto seed 202
(`docs/playthroughs/johto-202.md`, `j202-17-stuck-no-gave-egg`) was truly
stuck at 5 badges: Route 31 and everything behind it was out of reach. The
logic's ELM_EGG key area needs only the egg, so it accepted the order.

## Decision

`mod/elmegg.lua` wraps `script.command`: in ELMS_LAB, when the command is
`checkflag ENGINE_ZEPHYRBADGE`, the badge is held, Mr. Pokemon's egg was
received and not yet given, and the egg is in the bag, the command is
skipped. wScriptVar still holds the check before it (the aide's Togepi egg,
false on this path), so `iftrue ElmAideHasEggScript` falls through and the
cart's own ElmAfterTheftScript takes the egg, sets every event and scene,
and talks. `exports.elmEggFix.skipped` counts it. The logic is unchanged:
ELM_EGG needing only the egg is now true in play.

## Consequences

- Tested in `engine_takeover_test` through the engine's script VM with
  Elm's branch transcribed: no badge (the cart's path, no skip), the badge
  (skipped, egg taken), the badge without the egg in the bag or before Mr.
  Pokemon (the cart's aide line), egg already given (the cart's path).
- Kurt (ADR 0020) and Elm are the same kind of bug: a one-time story grant
  whose script is pre-empted by progress the shuffle can deliver early.
