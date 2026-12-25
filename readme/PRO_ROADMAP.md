# Simple Money Pro — product and implementation plan

**Decision draft (25 December 2026).** The existing Flutter app is the production source. Free and Pro are now both ad-free. This plan proposes changes; it does not activate a Play Console offer, change existing prices or lock out existing users by itself.

## 1. What we sell

**Promise:** Spend a little to understand where the rest goes. Turn your financial records into better decisions, without selling or uploading your financial data for advertising.

- Free: all core recording, bank SMS and notification detection where available, accounts, categories, transfers, debts, loans and repayment history, recurring bills, core dashboard and charts, backup/restore, sync, data export and everyday calculators. No ads or ad SDK. Keep the already-existing free budget and portfolio allowances; do not take away or delete users' records on downgrade.
- Pro available today: unlimited budgets (free 7); unlimited capped investment types (free 7 mutual funds and 7 ETFs, 3 each for crypto, metal and forex; stocks remain unlimited); premium appearance, color and wallpaper options. AI assistant is already implemented but the effective `AI_NEEDS_PRO` policy determines whether it is exclusive. Once paid access is intentionally enabled, use full AI access as the headline benefit. Do not advertise a feature as exclusive while it is free.
- Pro roadmap: personalized spending insights, confirmed-bill cash-flow projection, linked savings goals, configured-loan what-if planning and PDF reports with advanced comparisons. Keep the standalone calculators free; the premium benefit is analysis based on actual records and saved scenarios. No promises that an AI or forecast will make someone money.

## 2. Annual-first offer

India's current reference prices: ₹49/month, ₹300/year, ₹2,000 lifetime. ₹300/year works out to ₹25/month and about 49% less than paying monthly for twelve months. These are examples, not constants in the app. Don't change country prices without an explicit decision. If affordability deserves a regional pricing experiment, test it separately.

Recommended acquisition offer: **two calendar months free, then the annual subscription**. Two months is easier to explain than 50 days and covers two monthly cycles. Configure a new-customer annual-base-plan offer in Play Console; select only the eligible annual offer, ideally tagged with a stable agreed tag. Only display the trial when Play returns it. If there is no trial, show the actual annual price and normal purchase action. Avoid fake discounts, timers or assumptions about trial eligibility. No trial on monthly/lifetime unless deliberately configured later.

- Annual plan first and preselected; show the full billed amount clearly, then monthly equivalent and actual savings against 12 months of the monthly plan in the same currency. Calculate from current store prices. Hide savings if price, currency or period cannot be compared.
- Monthly and lifetime remain selectable and honest alternatives. Lifetime is one payment. No unsupported “most popular” claim; annual may be marked “Best value per year” if the comparison supports it. Never imply lifetime is annual.
- If trial is eligible: primary CTA “Try Pro free for 2 months”; directly adjacent text “Then ₹300/year, charged by Google Play. Cancel before [renewal date] to avoid charge.” Only show a calendar date when authoritative; otherwise use the store-provided period. If not eligible: “Get Pro · ₹300/year.” Use device locale formatting and the actual store price. No auto-start or purchase without the user tapping and confirming via Play.
- Show restore purchases, manage/cancel subscription link, terms and privacy; payment pending is not unlocked until purchase is confirmed. Trial is active entitlement; cancelling during trial shouldn't remove access before expiry. Users must retain access to their financial records when Pro expires.

Local copy: select from device locale region (no location/IP permission or billing-country marketing API). Validate store currency and price before any money comparison; when locale and currency differ or the sentence is not available, use neutral copy. Examples: India “A whole year of better money decisions.” Global “Small price. A whole year of smarter money decisions.” Generic headline above. Use factual monthly-equivalent amounts when available. Avoid hardcoded biryani/coffee claims unless the comparison is genuinely supported at that price; no assumption that any price is affordable.

## 3. First-run and offer timing

New setup should create confidence and get the person to useful records quickly. Welcome should explain the result (know where the money went), local privacy and no ads, then select currency, optional backup and optional smart tracking. Ask for permissions only at the relevant step, give Skip options and allow setup later. Restore paths should not import sample data or overwrite the existing database. No Pro paywall or trial activation during onboarding.

First offer: after onboarding has completed, at least 48 elapsed hours and at least five genuine recorded transactions, on a safe, idle Home visit. Never interrupt entering, deleting, paying, syncing, restoring or initial SMS import. Use a single dismissible in-app sheet or card; both Close and “Not now” visible. A direct tap on a Pro-only feature may explain the benefit and open Pro at any time. Dismissed promotional offer: no repeat for at least 7 days of meaningful usage, with a conservative cap. Existing paid/trial users never see acquisition prompts. Old installs: never treat an app update as a new install; do not create a startup flood of prompts. Preference keys are local and independent of financial records, no external tracking or forced registration.

Explain why before asking: preview a genuine applicable Pro insight or feature if available. Do not manufacture scary numbers or show another person's data. For brand-new datasets use a clearly marked example illustration or neutral copy.

## 4. Pro screen visual hierarchy

1. Compact app-native hero: “Spend a little to understand where the rest goes.” Badge: “No ads, for everyone.” Use one useful visual such as a real, privacy-safe insight illustration, not a giant crown occupying the viewport.
2. Existing benefits: real compact previews of AI assistance (only if gated), unlimited budget/portfolio tracking, premium appearance. Lead with practical benefits, keep themes secondary. Future insights only appear when implemented; avoid advertising unshipped features.
3. Annual selection as primary card, full localized yearly price, monthly equivalent, trial availability and savings. Two quieter rows for monthly/lifetime; not a misleading comparison grid. Sticky action button with transparent trial/renewal terms. Keep a compact optional “Compare plans” disclosure and show actual free allowances.
4. Paid user screen: thanks, active plan and status from the store, access management and restore. Do not repeatedly offer a second subscription. Expired user sees a gentle resume action, with normal free features intact.

Use existing app components, spacing, large money typography, accessible semantic labels, narrow-screen layout, theme accent and responsive max width. No artificial scarcity, countdown fake discounts, hidden cancel or forced payment method. Localization strings separate from logic with generic fallback; use ISO language/region and Play product prices, not guesswork.

## 5. Roadmap — local intelligence (build in this order)

### A. Spending insights (first premium differentiator)

Use `InsightsRepository`, `HomeRepository`, shared ledger/currency scope, and current categories rather than a parallel definition of spending. Add small, actionable cards for category changes across equal time windows, top repeat expenses, budget-risk pace, and likely recurring costs. Compare like-for-like complete periods or same elapsed days; state the comparison window. Use a minimum valid history/coverage before showing percentages; clamp zero denominators, do not treat absent records as zero spend, label missing exchange rates. Respect excluded/record-only EMI, balance adjustments, transfers, refunds, archived accounts and existing categories. Never call normal essential spending wasteful. Tap a card to its filtered underlying entries. Compute locally; memoize by month/currency/data revision.

Examples (clearly illustrative): “Food spending is ₹1,200 higher than the same days last month.” “Your shopping budget has ₹533 left with 7 days remaining.” “These recurring charges total ₹1,499/month.” Suggestions such as reviewing a subscription are optional, never automatically canceled.

### B. Cash-flow forecast (next 30/60/90 days)

Show separate **known upcoming payments** (confirmed recurring bills, future loan schedule and user-confirmed salary dates/income) and **estimated spending** (robust historical variable expenses) with clear assumptions. Use real cash balances per included account/currency, exclude investments and unavailable credit from spendable cash; distinguish cash movement from expense reporting. Existing future-recorded transactions already reflected in balances must not be applied twice. Loan EMIs already matched to a transaction or recurring bill count once; record-only loan history with no account effect and excluded reporting is not a cash-flow debit. Transfers between included accounts net out; external scope transfers treated correctly. Debt entries without an account movement don't create a forecast receipt. Uncertain debt repayment shown only if explicitly planned. Compute in native minor units, convert for combined views only with known rates, flag stale/missing rates. Do not infer exact payday based on salary amount alone; offer a confirmation step.

UI: current available cash, one compact projection with known vs estimated line, lowest projected balance and date, next bills list (tap to recurring/loan detail), optional scenarios. If insufficient history show known bills only, clearly labeled. Estimated amounts are not guarantees, never write projections to the ledger. User can remove an assumption or set expected dates. No predictive network request or financial advice claims.

### C. Linked savings goals

Existing free `savings_planner.dart` supplies correct daily/weekly/monthly math. Extend with persistent goals (target, deadline, designated savings account or manually earmarked amount, optional reminders), progress, suggested regular allocation, and editable scenarios. Goal allocations are not real transactions unless user explicitly chooses to transfer money; don't count the same money toward two goals or change accounts silently. Sync/import compatibility and explicit currency scope. Keep existing balances and goals readable if Pro ends; only advanced new planning is restricted.

### D. Loan what-if from configured loans

Use the loan domain's actual remaining principal, repayment terms and event history, rather than restarting the original loan. Compare scheduled finish against an optional extra one-time payment or monthly overpayment; show months saved, interest estimate and total remaining, with fees/penalty assumptions visible. Avoid guessing lender-specific flat-rate prepayment rebates or variable rate rules. Warn when required historical values are missing. Simulations are read-only until the user separately chooses an actual loan action; no ledger or repayment schedule changes in the preview.

### E. Advanced reports

Create compact monthly summaries and comparison periods with chosen accounts/currencies, category breakdown, cash flow and debt/loan principal vs interest where known. Export a readable paginated PDF with user-selected date range, optional branding and consistent currency typography. Preview before export/share; no hidden account identifiers or raw SMS unless expressly included. Existing user data export/backup remains free. No export to third-party service automatically.

## 6. Release/verification gates

- Build now: onboarding usability, annual-first Pro screen with localized prices, transparent offer selection and local promotional trigger; no new Pro feature claims before shipping. Set annual free-trial offer and review local prices in Play Console separately with user approval. Play test purchase accounts for eligible/ineligible trial, cancel, expiry, renewal, pending, lifetime and restore. Confirm existing purchases still work. Existing `ProController` already queries Google Play on start/resume, selects free trial from eligible offers and stores entitlement; tighten annual offer selection and ensure temporary Play unavailability is recoverable. Do not rely on an install timer for paid access. Keep cached access for a deliberate bounded offline policy (avoid sudden removal of basic data), and use server-validated Play expiry if a secure backend is deliberately added later. Never store Google Play credentials in the app. No mandatory user account simply to track trial.
- Ship insights A, forecast B, savings C, loan D and reports E independently. Each feature must pass synthetic tests for currency, data coverage, date boundaries, matched payments, middleman payments, transfers, account archive, edits and sync replay. Use real Android visual checks across Simple/Glassy/Aurora, narrow and wide layout, smooth sheet/navigation and chart-scroll behavior. No release APK unless the user requests it.
- Track only aggregate Play Console trial starts, trial-to-annual conversions after full trial window, renewals, cancellations, refund rates and retained usage where available; no new third-party analytics SDK. Decide whether 1 month or 2 months performs better only with sufficiently mature cohorts. A conversion rate is not proof of good user experience; also watch trial cancellation/refund and feedback. Never use billing-country API for marketing or target tracking.

## Cross-device Pro entitlement (separate from ledger sync)

- Android Play Store devices already restore the entitlement from the Google Play purchasing account. The Drive backup account may be different; a Drive sign-in alone must not assert ownership of Pro. Keep the existing purchase paths and restoration available to subscribers.
- Web/other devices cannot safely trust an editable boolean copied through Drive, or a client-side claim that a purchase exists. To support Pro across platforms, provide an explicit opt-in link from a verified Play purchase to the user's chosen verified sync identity (Google subject, not an email guessed by the client). Use a minimal backend with the Play Developer API for purchase verification, entitlement status, trial/expiry, refund/revocation and renewal; secure the service credentials on the backend only. Do not store bank messages, records, backup PINs or access tokens for ledger sync alongside the entitlement. Don't grant another account access simply because the email looks similar.
- A linked entitlement may issue a short-lived signed proof to authorized devices, with a bounded offline grace policy. Optionally sync only this signed receipt through the hidden Drive app folder: signature, verified linked subject, entitlement type, expiry and issuer version. A hidden folder is not an integrity boundary; every client checks the signature and subject, never an unsigned Pro flag. Check refresh/revocation, lifetime, pending purchase, account changes and restore; keep basic/free records available even when the entitlement is unknown. Offer a deliberate transfer/relink process, avoid multiple simultaneous claims for one purchase, and require explicit confirmation before changing the linked account. No backend or live billing change until this design is agreed and tested.

## Reference

Google Play subscription offer configuration: https://support.google.com/googleplay/android-developer/answer/140504?hl=en
Google Play subscription policy and clear trial terms: https://support.google.com/googleplay/android-developer/answer/9900533
Google Play Billing integration, billing-country usage restrictions: https://developer.android.com/google/play/billing/integrate#query-billing-config
