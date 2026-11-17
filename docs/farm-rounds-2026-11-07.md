# Farm round simplification — November 7, 2026

Implemented across web, iOS, and Android. Home colours use the saved round; sessions and calendar dates do not advance it. New rounds require a confirmed Settings action. History remains available; an unused round can be undone. Missing downloaded progress shows a retry error.

## Validation and rollout

- iOS focused Farm list/performance tests passed, including active-round persistence, cache isolation, and pending outcomes.
- Device Debug build succeeded and installed on Daniel’s iPhone 18 Pro Max (`com.danielphillippe.FLYR`). Initial launch attempt was blocked because the phone was locked. This is not an App Store release.
- Android: 16 focused Farm/round-status tests passed, zero errors/failures. Not installed or released.
- Web: 35 isolated database assertions, 20 cycle assertions, touch-plan checks, and browser checks at 320/390/1100 px passed. Focused lint has zero errors, three existing warnings. Full TypeScript has unrelated pre-existing diagnostics.
- Production migration `20261107010000_simplify_farm_rounds` applied and verified. Bowmanville remains round 1 with all 137 outcomes.
- Web changes isolated from concurrent work in commit `2e1e4817a7186703d5f5a9a62ac835adf6624869`, merged PR https://github.com/danielphillippe27-netizen/flyrpro/pull/46.
- Production web deployment `dpl_Bn5kpHNN6azYkJWbbXNedT6jx2cK` started; final status recorded below.

No live round was advanced for testing. Outdoor and cross-device offline walkthroughs have not been performed. Native worktrees contain other pre-existing work; the installed Debug build includes the current iOS worktree.

## Final web release

Production deployment reached READY on November 7; Next.js build took approximately 155 seconds. Commit `2e1e4817a` is pushed to main and PR #46 is merged. Domains include https://wolfgrid.app. Post-release deployment error/fatal scan returned no matching logs (short observation window, not an authenticated walkthrough). Drain configuration could not be verified: the management endpoint returned 404. Phone remains installed but locked; launch verification is pending.
