# Rescu bug fixes

## RES-101 · Search results arrive out of order

Every request could overwrite the results and clear the loading flag, even after a newer query was typed. The controller now gives each query a sequence number and only applies the current request's result and loading state. Clearing the field invalidates pending requests immediately. Debouncing would reduce traffic but would still allow an earlier request to finish last, so it was left out. The test completes requests in reverse order and clears the query while a request is pending.

## RES-102 · Countdown updates after leaving My orders

The widget started a periodic timer without retaining or cancelling it. Its `State` now owns the timer and cancels it on disposal. Checking `mounted` in the callback would stop the exception while leaving the timer running. The widget test removes the countdown and advances the test clock past several ticks.

## RES-103 · Closed details screens keep requesting availability

The cart service lives for the session. Its subscription kept old details controllers alive because the `Worker` returned by `ever` was discarded. Each controller now disposes its worker on close. Availability requests also check the controller lifecycle and request order before applying a response. Moving all availability checks to the add button would lose refreshes triggered by other cart changes. The test verifies that only the active controller makes a request and that a response arriving after navigation is discarded.

## RES-104 · Refresh races with pagination

Refresh reset the page counter before its request completed, while an older pagination request could still append items or roll back the shared cursor. A refresh now invalidates earlier pagination requests. The cursor advances only after a successful response for the current feed, and failures leave the last successful page available for retry. Deduplicating by ID would hide duplicate cards while still allowing stale responses to change the cursor and footer. The test controls the response order and verifies all three pages appear exactly once.

## RES-105 · Home scroll performance and image memory

Each scroll offset update rebuilt the entire scaffold and recreated the feed's full list of card widgets. Full-resolution image decodes also consumed cache memory regardless of display size. The feed now builds cards lazily with a sliver, scroll-dependent state updates only at the app bar and button thresholds, and network images request a decode width based on the available display size and device pixel ratio. Widths are bucketed in 64-pixel increments to reuse cache entries across nearby layout sizes. Unbounded layouts retain the default decode behavior. Lowering Flutter's global cache limit would also affect unrelated screens and would leave the unnecessary builds and oversized decodes in place.

The widget regression uses a 100-deal feed, checks that scrolling across the app bar threshold preserves the visible card instance, and verifies that the image has a decode width. Flutter detected no Android or iOS target in the test environment, so I could not capture before-and-after DevTools frame and memory measurements.

## RES-106 · Bangkok pickup time and calendar day

Formatting used the UTC hour directly, and the filter compared only the day of the month against the device clock. The display and filter now use UTC+07:00, matching the market offset used by the simulated backend. The filter compares year, month, and day and retains its documented start-date behavior for overnight windows. Device-local conversion would produce different results for a customer outside Thailand. The tests cover UTC-to-Bangkok date rollover, identical day numbers in different months or years, and overnight display.

## RES-107 · Deal deep links have no in-memory model

Catalog navigation passed a `DealModel`, but a deep link supplies a query ID. The details page now accepts the existing model when it matches the route ID and fetches by ID for links. While a request is pending it shows progress. A failed request can be retried, and a malformed ID is handled without a cast exception. Each route has its own controller so a link can open over another details page. Requiring the home feed to supply every linked deal would fail to open items on unloaded pages. The tests exercise lookup, retry, analytics attribution, adding the linked deal to the bag, and returning to it after opening a second link.

## F-1 · Live flash-sale countdowns

The flash rail, deal cards, and details page read the same absolute deadline from the deal model. Mounted countdowns share one presentation timer. Each tick rebuilds the countdown labels. Card and button interaction changes only when the sale expires, at which point the label displays `Expired`. The countdown derives remaining time from the deadline on every tick, so missed ticks do not extend the sale. Positive partial seconds round up so the label never displays `00:00` for a deal that can still be added.

The bag checks deadlines when adding items and before starting checkout. It schedules one timer for its nearest expiry so it can remove expired lines and show a notice even while no deal screen is open. Multiple lines due at the same time share a notice. A checkout already submitted keeps its original request snapshot. Per-card periodic timers were considered and rejected because they would multiply scheduled callbacks and tie expiry to which cards happen to be mounted.

Unit tests cover formatting and exact-deadline rejection. Widget tests drive 100 mounted countdowns and verify that a normal tick changes the labels without rebuilding the cards, then check that expiry disables them. A fake clock also verifies timed bag removal, quantity updates, and expiry notices. The rebuild check is automated. Frame and memory profiling for this feature is pending.

## F-2 · Deal impressions

The home feed, flash rail, and search each wrap their mounted cards in a visibility detector. A card starts a one-second timer when at least half of its area is visible. Falling below half, leaving the foreground, or covering the route cancels that timer. Visibility callbacks run at the end of each rendered frame so a brief dip between frames sampled by a slower interval does not count toward the dwell. Scrolling updates the measurement without rebuilding the card, and a recorded card disables its detector.

The session-wide analytics service deduplicates by deal ID and records the source and zero-based position of the first qualifying card. Impressions appear immediately in Analytics debug and wait in a separate upload queue. The queue sends at 10 impressions or 15 seconds after its first event. An in-flight batch does not reset the deadline for new arrivals. A failed batch stays in memory and retries after 15 seconds. A new app session starts with an empty queue and deduplication set. Timing from the first visible pixel would overcount barely visible cards. Deduplicating in each screen would overcount the same deal appearing in multiple surfaces.

Tests cover the 50% boundary, interrupted dwell during scrolling and navigation, the debug screen, deduplication across sources, both batching triggers, and retry while new events are waiting. Device-level frame profiling is pending.

## F-3 · Stock reservations

The bag adds a pending unit immediately and confirms it with the existing reservation API. If the request fails, the bag removes only that pending unit, preserves any confirmed units, and explains what happened. The same line accepts one pending addition at a time. Other lines can reserve independently. If the user removes a line before its request completes, a late confirmation is released instead of bringing the line back.

Each unit has its own hold. This lets the bag decrease a line by releasing exactly one ID and avoids requesting replacement stock while still holding the original allocation. The cart groups units visually by deal. Checkout flattens them into one API entry per reservation and passes every ID. The line countdown shows the next hold to expire. Only due units are removed, and the bag shows a notice. A flash expiry still removes the whole line and releases its holds.

Checkout starts only with confirmed holds and locks the bag while the request is in progress. Local expiry processing waits for the response so the client does not release a hold that the request still needs. If the server returns 410, it does not identify which ID failed. The client clears the submitted holds and asks the user to re-add the items. Other failures preserve holds that are still valid. A failed release is logged and the server deadline remains the fallback. Holds exist in memory for the current session.

Tests cover optimistic confirmation, 409 rollback, quantities, late responses, exact checkout payloads, timed removal of individual units, and a 410 response that arrives during checkout.

## Design questions

**Q1.** A GetX controller is initialized and closed by dependency registration and route ownership. A widget's `State` is created, updated, and disposed by Flutter when its element changes. RES-102 belongs to widget disposal because the timer updates widget state. RES-103 belongs to controller closure because its worker subscribes to a session-wide service.

**Q2.** An `Obx` that observes a fast-changing value can rebuild everything returned by its builder. On Home, the scroll offset affected the app bar shadow and scroll-to-top button. Each now observes only its own threshold, and the body observes feed data and filter state.

**Q3.** Give the date predicate an explicit reference instant and assert concrete results around Bangkok midnight. A pickup starting at 23:00 UTC on January 31 should display 06:00 and match February 1 in Bangkok. Use identical day numbers in different months and years to catch a partial comparison.

## AI usage

Codex traced the code, implemented the fixes, and authored tests. Two initial assumptions changed after reading the code. The idea of using the device timezone for pickup dates was replaced after finding the market offset in the API. A proposed mobile route based on the app's configured initial route was incomplete because Flutter gives the platform's launch route precedence. GetX already extracts the path and query parameters from the full URI, so the implementation retains the existing app entry point and verifies platform launch in a widget test.

## Time spent

Approximately 8 minutes of elapsed Codex work, including SDK setup and verification. With another day I would profile the original and fixed home feed on a mid-range Android device using the same scroll sequence and compare frame times and decoded image memory in DevTools.
