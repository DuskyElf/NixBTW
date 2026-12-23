# `ardia browse script` and `ardia repl`

Use `ardia browse script --close` for read-only multi-site scraping and one-shot tasks. Always print raw source URLs and key extracted rows in script output before summarizing. For example, list the first five links with visible labels on a documentation page without following them:

```sh
ardia browse script --close <<'EOF'
return await withTab('https://developer.mozilla.org/en-US/docs/Web/JavaScript', p =>
  p.evaluate(() => Array.from(document.querySelectorAll('main a[href]'),
    a => ({ label: a.innerText.trim(), url: a.href }))
    .filter(link => link.label).slice(0, 5)));
EOF
```

Prefer `ardia repl` for multi-step forms, canvas/grid apps, interactive exploration, and keep-tab workflows. `ardia repl` runs JavaScript in a persistent, sandboxed QuickJS runner attached to the running Ardia browser. Top-level variables, helper functions, and tab handles persist across calls in the same session, and large return values or logs spill to `$out1`, `$out2`, ... so you can filter them in the next call without re-fetching.

## Invocation

```sh
ardia browse script --close -e "return await withTab('https://example.com', p => p.title())"
```

- Inline: `ardia repl 'return await page.title()'` or `ardia repl -e 'return await page.title()'`
- File: `ardia repl -f task.js` or `ardia repl task.js`
- Auto-cleanup: `ardia browse script --close <<'EOF' ... EOF` closes every tab opened during that call when it finishes (even on error) without discarding the return value. Add `--keep <label|tabId|all>` (repeatable) or call `await keepTabs(p)` inside the script to leave specific result tabs open while closing the rest.
- Reset scope: `ardia repl --reset` clears persistent REPL variables (keeps `state`).
- Save large output: `ardia repl --out rows.json <<'EOF' ... EOF` (`.csv` writes a table).
- Timeout: `ardia repl --timeout 3m` (default 90s, max 10m).
- Non-persistent one-shot: `ardia browse script <<'EOF' ... EOF` runs in a fresh scope without persisting variables.

## Tabs & Parallel Execution

Every tab handle returned by `openTab`, `openTabs`, `withTab`, `withTabs`, `attachTab`, `attachActiveTab`, or `getTabByTargetId` is **target-bound**: calling methods on `p1` and `p2` under `Promise.all` runs them concurrently without switching active tabs or clobbering refs.

```sh
ardia browse script --close <<'EOF'
return await withTabs([
  'https://example.com/a',
  'https://example.com/b',
  'https://example.com/c',
], async (pages) => Promise.all(pages.map(async (p) => ({
  url: p.url(),
  title: await p.title(),
  heading: await p.locator('h1').first().text(),
}))));
EOF
```

- `openTab(url?, { label?, background? })` -> target-bound `Page` handle (`owned: true`).
- `openTabs(urls, opts?)` -> opens all URLs in parallel background tabs and returns `Page[]`.
- `withTab(url, async (p) => ..., opts?)` -> opens one tab, runs callback, closes tab in `finally`.
- `withTabs(urls, async (pages) => ..., opts?)` -> opens tabs in parallel, runs callback, closes all in `finally`.
- `closeTab(p?)` -> closes an owned tab or cleanly detaches a borrowed user tab (never throws if already closed).
- `closeTabs(listOrOpts?)` / `closeAllTabs(listOrOpts?)` -> closes listed tabs, all session-managed tabs, or with `{ keep: [p, 'results'] }` / `{ keep: 'all' }` closes all owned managed tabs except those matching `keep` (by `Page` handle, `targetId`, `tabId`, or `label`; never closes user/unowned tabs).
- `keepTabs(...items)` -> registers `Page` handles, `targetId`, `tabId`, `label`, or `'all'` so `--close` leaves them open at script exit.
- `attachActiveTab()` -> returns a target-bound `Page` for the user's currently active tab (`owned: false`).
- `attachTab(idOrUrlOrTitle)` -> attaches to an existing browser tab by `tabId`, `targetId`, `label`, URL, or title.
- `getTabByTargetId(targetId)` -> returns the target-bound `Page` for that target ID.
- `listTabs()` / `listBrowserTabs()` -> lists all open browser tabs.
- `tabs` -> array of active `Page` handles opened or attached in this REPL session.
- `page` -> default session tab (auto-adopts active tab on first REPL use if no tab is open yet).

## Snapshots & Screenshots

`snapshot(pageOrOpts?, opts?)` captures an accessibility tree with `@eN` refs and automatically computes a compact line diff against the previous snapshot of that same tab and options:

```js
const s1 = await snapshot(p, { interactive: true });
console.log(s1.text);
await p.getByRole('button', { name: 'Load more' }).click();
const s2 = await snapshot(p, { interactive: true });
console.log(s2.text);
```

- Returns `{ tree, diff, text }` (`text` is `diff` when shorter than the full tree, otherwise `tree`; printing or returning the object emits only `text`).
- Pass `{ diff: false }` to always return the full tree.
- Options: `interactive` (`-i`), `compact` (`-c`), `depth` (`-d`), `selector` (`-s`), `urls` (`-u`), `all` (`--all`), `cached` (`--cached`, reuses a recent snapshot when DOM, styles, scroll, viewport, focus, and form values are unchanged), `fold` (`--fold`, compacts repeated sibling subtrees into one-line rows while keeping all refs).
- `page.screenshot({ format?, quality?, scale?, marks?, region?, inline? })` supports compact JPEG and WebP (`format: "webp", quality: 75`) and inline display.
- `annotatedScreenshot(p?, opts?)` takes an annotated screenshot with numbered ref overlays and returns `{ path, ... }`.
- `display(shot)` attaches a screenshot result inline when supported (transferred directly in memory over MCP).

## Locators (Playwright-Compatible)

Every `Page` (`p` or `page`) provides lazy, chainable locators scoped to that tab:

- `p.locator(selector, { hasText?, hasNotText?, has?, nth? })`
- `p.getByRole(role, { name?, exact?, within?, nth? })`
- `p.getByLabel(textOrRegex, { exact? })`
- `p.getByText(textOrRegex, { exact? })`
- `p.getByPlaceholder(textOrRegex, { exact? })`
- `p.getByTestId(id)`
- `p.getByAltText(textOrRegex, { exact? })`
- `p.getByTitle(textOrRegex, { exact? })`

Locator chaining & actions:
- Chaining: `.locator(sub)`, `.filter({ hasText, hasNotText, has })`, `.first()`, `.last()`, `.nth(i)` (supports `-1`), `.getByRole(...)`, `.getByText(...)`, `.getByLabel(...)`.
- Actions: `.click(opts?)`, `.dblclick(opts?)`, `.fill(val)`, `.clear()`, `.type(val)`, `.pressSequentially(val)`, `.press(key)`, `.selectOption(...vals)`, `.check()`, `.uncheck()`, `.setChecked(bool)`, `.hover()`, `.focus()`, `.dragTo(target)`, `.editCell(val)`, `.setInputFiles(files)`, `.scrollIntoViewIfNeeded()`.
- Reads: `.text()` / `.innerText()` / `.textContent()`, `.allTexts()` / `.allInnerTexts()`, `.allAttrs(name)` / `.allAttributes(name)`, `.allValues()`, `.allBoxes()` (bulk reads up to 1,000 elements), `.innerHTML()`, `.inputValue()`, `.getAttribute(name)`, `.boundingBox()`, `.count()`, `.isVisible()`, `.isHidden()`, `.isChecked()`, `.isEnabled()`, `.isDisabled()`, `.isEditable()`, `.evaluate(fn, ...args)`, `.evaluateAll(fn, ...args)`, `.screenshot(opts?)`, `.waitFor({ state?, timeout? })`, `.waitForText(expected, opts?)`, `.all()`.

## Events, Context & Viewport (Playwright-Compatible)

- `p.waitForEvent("popup" | "download" | "dialog", { timeout?, predicate? })` resolves with the next such event on that tab since the call began (within 30 s unless `timeout` says otherwise, one deadline across every event `predicate` turns down): a popup is a target-bound `Page`, a download is `{ filename, state, url }` (`.suggestedFilename()` works too), a dialog is `{ type, message, defaultValue, autoAccepted, accept(text?), dismiss() }`, answered on the tab it opened on. Start it before the action: `const [popup] = await Promise.all([p.waitForEvent("popup"), p.click("a[target=_blank]")]);`. An action that opens a confirm or prompt fails fast with `dialog_blocked`, so catch that and answer through the dialog object.
- `p.context()`: `.pages()` (known handles at once; `await` it for every tab), `.newPage(url?)`, `.cookies(urls?)` (every cookie in the browser context, or those for the given URLs), `.clearCookies()`.
- `p.setViewportSize({ width, height })` (a hidden tab this session opened) and `await p.viewportSize()`.
- Popups, downloads, dialogs and tabs closed outside the session that nothing waited for are queued and show up after the reply to the session's next main-lane command (a `script` shows them after its own reply), not after reads that can run beside the queue (`session info`, `console` or `errors` without `--clear`, a listening `cdp` call) or a `cdp` or `notes` call aimed at another tab, as `→ async browser event(s):` lines, inside the untrusted-content markers.

## High-Level Structured Extractors

Prefer these over manual DOM scraping when they fit:

- `p.read(opts?)`: clean main content with nav chrome folded (`{ selector, nav, raw, outline, filter, limit, scroll, full, data }`).
- `p.form(opts?)`: returns `{ text, fields, submits, count, url }` for all fields and submit buttons. Pass `{ all: true }` to include hidden fields and gently scroll tall forms to auto-discover lazy-mounted sections (restoring scroll position afterwards; pass `{ all: true, noScroll: true }` to skip scrolling).
- `p.query(sel, { fields?, limit?, all? })`: extracts matching cards/rows or HTML tables directly into JS objects.
- `p.runPlan(steps, { stopOnError? })`: runs a declarative sequence of actions (`click`, `fill`, `fillForm`, `select`, `check`, `uncheck`, `press`, `hover`, `goto`, `wait`, `assertText`, `snapshot`, `read`, `query`, `evaluate`, `sleep`) in one turn with per-step `expect` assertions and timing.
- `p.paginateAll({ extract, next, maxPages?, dedupeBy?, waitMs?, changeTimeoutMs?, waitForSelector? })`: extracts and deduplicates structured rows across multiple pages in one turn, stopping when `next` disappears, disables, or rows stop changing.
- `p.fetch(url, { method?, headers?, body? })`: runs `fetch()` inside the page with browser cookies and parses `.json` automatically.
- `readUrls(urls, { selector?, concurrency?, maxChars? })`: fetches multiple same-site URLs in parallel using the tab's cookies without opening tabs.
- `read(urls | { links, selector, limit, http, auto, tabs, fetch, maxChars })`: reads multiple pages in parallel, as `ardia browse read` does: same-origin URLs through an in-tab fetch first, everything else (and any page the fetch can't read whole) in background tabs. `tabs: true` always uses background tabs (pages that need their scripts to run), `fetch: true` uses only the in-tab fetch, `maxChars` caps each page's text, and `auto: true` tries plain HTTP first and falls back on SPA shells.

## Page Methods & DOM Evaluation

- Navigation: `p.goto(url)`, `p.back()` / `p.goBack()`, `p.forward()` / `p.goForward()`, `p.reload()`, `p.url()` (synchronous on tab handles), `p.title()`, `p.content()`.
- Bulk reads & waiting: `p.allTexts(sel)`, `p.allAttrs(sel, name)` / `p.allAttributes(sel, name)`, `p.allValues(sel)`, `p.allBoxes(sel)` (up to 1,000 elements), `p.waitForText(sel, expected, opts?)` or `p.waitForText(expected, opts?)`.
- Waiting: `p.wait(ms | sel | { text, url, load, fn, state, timeout })`, `p.waitForSelector(sel, opts?)`, `p.waitForURL(glob, opts?)`, `p.waitForLoadState(state?, opts?)`, `p.waitForFunction(fn, arg?, opts?)`, `p.waitForTimeout(ms)`, `sleep(ms)`.
- Input: `p.click(sel)`, `p.fill(sel, val)`, `p.fillForm({ sel: val })`, `p.select(sel, val)`, `p.press(key)`, `p.keyboard.type(text)`, `p.keyboard.press(key)`, `p.keyboard.down(key)`, `p.keyboard.up(key)`, `p.mouse.click(x, y)`, `p.mouse.clickBatch([[x, y], ...], { button?, count?, delayMs? })`, `p.mouse.stroke([[x, y], ...], { button?, delayMs? })`, `p.mouse.wheel(dx, dy)`, `p.scroll(dir, px)`, `p.setInputFiles(sel, files)`. For canvas/grid interactions, use `p.mouse.clickBatch` / `p.mouse.stroke` instead of per-click loops.
- DOM evaluation (runs in the page's main world; pass script variables as trailing JSON arguments):

```js
const min = 100;
const matches = await p.$$eval('tr', (rows, min) =>
  rows.map((r) => ({ name: r.cells[0]?.textContent?.trim(), val: Number(r.cells[1]?.textContent) }))
      .filter((r) => r.val > min), min);
```

- Frames: `const frame = (await p.frames()).find((f) => f.url.includes('/embed/')); await frame.$$eval('li', ...);`
- Receipts & assertions: pass `{ receipt: true }` to an action (or use `p.act.click(sel)`) to inspect URL/title/DOM changes, and `await p.assertText('Saved', { timeout: 3000 })`.
- Timeouts: actions take Playwright's `{ timeout: ms }` (`p.click(sel, { timeout: 15000 })`, `p.locator(sel).fill(v, { timeout })`); it is how long the action waits for its element (3 s without it).
- Persistence: top-level `const`/`let`/`var`/`function` bindings survive across `ardia repl` calls; `state` survives even timeouts and `--reset`.
- Raw fallback: `browse('network', 'requests')` runs any `ardia browse` command and returns `{ text, data }`. `browse('close')` is refused inside a script so it cannot end the daemon mid-run or discard your return value; pass `--close`, wrap tabs in `withTab`/`withTabs`, or call `closeTabs()` instead.
