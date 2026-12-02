# Phase 4 — UI/UX Improvement Plan

**Status:** IN PROGRESS  
**Development branch:** `work/phase-4-ui-ux`  
**Base:** Phase 3 development branch after the verified CI reliability fix was integrated  
**App ID:** `com.ilovetajul.financeflow`

## Scope and guardrails

Phase 4 improves presentation, usability and accessibility without changing the financial rules or stored data. Preserve:
- Integer-poisha financial calculations and the Phase 1 integrity fixes.
- Debt-linked transaction protection and Phase 2 restore/security safeguards.
- SQLite schema version 3 and backup format version 2 unless a separately reviewed migration is essential.
- The production Android package ID and release-signing certificate.
- Existing transaction, category, debt, report and backup behaviour.

No UI change may silently change a balance, date boundary, amount, debt entry or backup/restore result. Do not introduce a budget data model as a visual-only placeholder; any new budget feature belongs in the advanced-features phase unless an existing model is found.

## Workstreams

### 4.1 Typography and visual foundation — first implementation slice
- Use the bundled `NotoSansBengali` font consistently for Bengali and Latin UI text.
- Remove references to the undeclared `Syne` family so text does not depend on an unavailable font.
- Keep a consistent type scale, readable line height and clear number emphasis.
- Keep the design tokens centralised in `lib/app/theme.dart`.

### 4.2 Navigation and accessibility
- Improve navigation clarity and selected-state feedback.
- Add screen-reader labels and semantic selected/button states to navigation controls.
- Keep interactive targets comfortably touchable and prevent labels from clipping on narrow screens.
- Verify keyboard/focus behaviour where supported.

### 4.3 Dashboard and financial overview
- Improve balance, income, expense, debt summary and recent-activity hierarchy.
- Preserve the selected-month calculation and all existing date/poisha rules.
- Make small-screen layouts resilient to long Bengali labels and large amounts.

### 4.4 Transaction, history, search and category flows
- Improve add/edit transaction form hierarchy and validation feedback.
- Make history and search filters easier to understand.
- Give categories clearer type separation and empty/error feedback.
- Preserve debt-linked transaction edit/delete restrictions.

### 4.5 Theme system
- Implement a real Light/Dark theme system with a persisted user choice.
- Ensure the choice applies consistently to screens, dialogs, charts, navigation, inputs and system bars.
- Do not expose a theme toggle until both palettes are actually supported by the relevant screens.

### 4.6 Loading, empty and error states
- Distinguish loading from a genuinely empty ledger.
- Show retryable errors without presenting failed data loads as zero balances.
- Keep refresh and save feedback clear and non-blocking.

### 4.7 Responsive and accessibility review
- Check narrow Android widths, larger text scaling and portrait layouts.
- Check contrast, semantic labels, focus order and touch targets.
- Avoid horizontal overflow and clipped amounts.

## Acceptance criteria

- [ ] No unresolved font-family references remain in app UI.
- [ ] Bengali and English labels render consistently using bundled assets.
- [ ] Navigation controls expose meaningful semantics and selected state.
- [ ] Dashboard, transaction, history, search and category screens remain usable on narrow screens.
- [ ] Loading, empty and error states are distinct and accurate.
- [ ] Light/Dark selection persists and is applied across the whole app before being considered complete.
- [ ] Existing financial, debt, backup and restore tests remain green.
- [ ] `flutter analyze`, full `flutter test`, Debug APK and Release APK/AAB CI gates pass.
- [ ] Real-device checks are reported separately; CI is not claimed as a substitute for device testing.

## Testing checklist

- [ ] Full automated test suite.
- [ ] Widget tests for theme typography and navigation semantics.
- [ ] Widget tests for loading/empty/error state distinctions.
- [ ] Regression tests for selected-month totals and debt-linked edit/delete guards.
- [ ] Release package ID and signing-certificate verification.
- [ ] Android device checks at normal and enlarged text sizes.
- [ ] Manual light/dark review across all app screens once implemented.

## Progress

- [x] Phase 4 branch created from the verified Phase 3 development branch.
- [x] 4.1 first slice: replaced undeclared `Syne` references with bundled `NotoSansBengali` and set the app theme font family.
- [ ] Add/verify typography regression test.
- [ ] 4.2 navigation and accessibility.
- [ ] 4.3 dashboard and financial overview.
- [ ] 4.4 transaction, history, search and category flows.
- [ ] 4.5 full Light/Dark theme system.
- [ ] 4.6 loading, empty and error states.
- [ ] 4.7 responsive and accessibility review.
