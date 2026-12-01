# How much time Pitstop saves, measured

Pitstop runs only the tests a change can affect
([how it works](../README.md#how-it-works)). This page answers three questions about it, each
with its own kind of measurement:

| Question | How it was measured | Section |
|---|---|---|
| How fast is a run after one small change? | A fixed list of changes to each project (a docs edit, one method, a template, a settings file and so on), each timed next to the whole suite | [One change at a time](#one-change-at-a-time) |
| How much does a project save over its real commits? | The project's own recent commits, replayed one by one | [Real commits](#real-commits) |
| Does it ever skip a test that would have failed? | Small bugs planted in code the tests run, to see whether the tests Pitstop picks catch every bug the whole suite catches | [Did it miss anything?](#did-it-miss-anything) |

Three projects were used:

| Project | What it is | Tests | Test command |
|---|---|---|---|
| [Fizzy](https://github.com/basecamp/fizzy) | A Rails 8 app | 2,708 (Minitest, 12 processes at once) | `bin/rails test` |
| [RuboCop](https://github.com/rubocop/rubocop) | A code checker, plain Ruby | 36,505 (RSpec, one process) | `bundle exec rspec` |
| [Dead Heat](https://github.com/liiran/deadheat) | A small gem whose tests start real Rails apps | 95 (Minitest) | `bundle exec rake test:once` |

Measured in November 2026, at commits `67305be` (Fizzy), `a97adf3` (RuboCop) and `c649a88`
(Dead Heat). The single changes, the cost of recording and RuboCop's replayed commits were
measured again on 30 November, after the recorder changed (see
[What recording costs](#what-recording-costs)).

## The short version

| Question | What was measured | Where |
|---|---|---|
| How fast is a run after one small change? | **Fizzy: 3 to 7 s where the whole suite takes 19.** A change inside one controller action, template, job or model method ran 9 to 205 of the 2,708 tests. **RuboCop: 38 s where the whole suite takes 185.** A change inside one cop ran 80 of the 36,505 tests. | [One change at a time](#one-change-at-a-time) |
| How much does a project save over its real commits? | **37% of the test time on Fizzy, 26% on RuboCop.** Fizzy's last 29 commits took 6.6 minutes with `pitstop run` and 10.4 with the whole suite each time. RuboCop's last 8 took 19.3 minutes and 25.9. | [Real commits](#real-commits) |
| Why is that so much less than one small change saves? | **Most real commits run everything, and rightly.** 16 of Fizzy's 29 did (ten library updates, two settings files, four changes to code that runs when a file loads), and 5 of RuboCop's 8. A test can depend on such a change without running a line of it, so Pitstop doesn't narrow it. | [Real commits](#real-commits) |
| Does it skip a test that would have failed? | **No planted bug got through.** 106 small bugs were planted one at a time: 60 inside methods, 40 outside them and 6 inside methods that real commits had just added. The whole suites fail for 81 of them, and `pitstop run` failed for every one of those. The 81 bugs broke 27,670 tests that the map knows, and each was looked for among the tests Pitstop picked: none was left out. (Another 41 failed that the map has no entry for: see [Planted bugs](#planted-bugs).) | [Did it miss anything?](#did-it-miss-anything) |
| What does the map cost? | **Recording takes 1.2 to 1.5 times a plain run, and has to be redone at every merge.** Asked what it would pick from a map three commits old, Pitstop ran everything at 25 of Fizzy's 27 commits. | [What recording costs](#what-recording-costs), [In CI](#in-ci) |
| Does CI get faster? | **The test step does, once the recording is paid for.** The main branch runs the slower `pitstop record`, and each run on a pull request is shorter. On Fizzy a pull request is ahead from its first test run, on RuboCop from its third. | [In CI](#in-ci) |
| Where does it not help? | **A suite whose time goes to a few broad, slow tests.** Dead Heat's tests start whole Rails apps. A change to nearly any file runs them, and `pitstop run` was a second slower than the whole suite. | [Dead Heat](#dead-heat) |
| What can it still miss? | **A test that depends on a change without running or reading it.** The known cases are listed, with the setting or the workaround for each. | [What can still be missed](#what-can-still-be-missed) |

Two more things this page records:

- **A changed file runs the tests that read it**, not only the tests that ran its lines. A
  spec that checks the changelog runs when an entry changes. A stricter setting also runs the
  tests that came after a reader, and with it RuboCop saves 15% over its history, not 26%
  (see [Files that tests read](#files-that-tests-read)).
- **Measuring this found four bugs in Pitstop, and reading its rules again found two more**,
  all fixed. Three of the six let a failing test be skipped (see
  [Did it miss anything?](#did-it-miss-anything)).

## Words used on this page

- **Whole suite:** the project's normal test command, running every test, without Pitstop.
- **`pitstop run`:** Pitstop's command. It picks the tests the change can affect and runs them.
- **The map:** the file `pitstop record` leaves. For each line of the project's code, it lists
  the tests that ran that line at one commit.
- **Picked:** the tests `pitstop run` decided to run for a change.
- **Ran everything:** Pitstop couldn't tell which tests a change affects, so it ran the whole
  suite, and said which file and why. This is the safe answer, not a failure.
- **Tests that always run:** the tests that failed or were skipped when the map was recorded.
  Their lines weren't all recorded, so every `pitstop run` includes them: six on Fizzy, eight
  on RuboCop.
- **"5× faster" and "37% less":** the whole suite's time divided by `pitstop run`'s, and the
  share of the whole suite's time that `pitstop run` didn't need.

## How it was measured

- **Whole suite** is the project's normal test command, without Pitstop.
- **With Pitstop** is `pitstop run`, the whole command: reading the map, asking git what changed,
  picking the tests, running them, and checking that every picked test ran.
- Both are timed from the moment the command starts to the moment it exits, on the same machine,
  in the same session, taking turns.
- Every command runs with a terminal attached, the way you run it yourself. This matters more than
  it sounds: Fizzy's progress bar makes its whole suite take 54 s when the output goes to a file
  and 20 s in a terminal. Timing to a file would have made Pitstop look more than twice as good
  as it is.
- In the tables of single changes, each time is the middle one of three runs (for RuboCop, the
  mean of two).
  In Fizzy's replay each side counts with the best of two or three timings; in RuboCop's, each
  commit was timed once (the reasons are there). A commit where Pitstop runs everything isn't
  timed twice: `pitstop run` is then the whole suite plus the picking, and that is what's counted.
- The single changes were timed on 30 November. Fizzy's replay was timed before the 26th, and
  the three RuboCop commits that pick some of the tests were timed again on the 30th. The
  machine is not equally fast every day (Fizzy's whole suite has taken 19, 20 and 25 s). Both
  sides of every row were timed in the same session, so the differences hold; the seconds of
  one table shouldn't be set against another's.
- The map is recorded before the timing starts. What recording costs is its own section.
- The machine is a desktop in everyday use (AMD Ryzen 5 9600X, 6 cores and 12 threads), running
  the projects in Linux containers with an 8 GB memory limit, on Ruby 4.0 (Dead Heat on 3.4).
  It is not a quiet lab machine: a browser and other programs were open.

These are the numbers research on test selection reports: the share of tests picked, the time
from start to finish next to running everything, and the cost of collecting the map
(see [What other tools publish](#what-other-tools-publish)).

## One change at a time

- **What was done:** one change was made to the project, `pitstop run` and the whole suite were
  each timed, and the change was undone. Then the next change. The list of changes is in
  `bench/e2e/<project>.txt`, and the map was recorded beforehand at the same commit.
- **How to read a row:** "Tests run" is how many tests Pitstop picked, out of all the project's
  tests. "Whole suite" and "With Pitstop" are how long each command took from start to exit.
  "Difference" is the first time divided by the second.
- **What it shows:** how long you wait after one edit. That depends almost entirely on how many
  tests reach the code you changed, so the rows run from a handful of tests to all of them.

### Fizzy

<!-- changes:fizzy -->
| What changed | Tests run | Whole suite | With Pitstop | Difference |
|---|---|---|---|---|
| Docs only (only the always-run skipped tests) | 6 of 2,708 (0.2%) | 19.1 s | 2.3 s | 8.3× faster |
| Comment only (the same always-run tests) | 6 of 2,708 (0.2%) | 19.1 s | 2.3 s | 8.2× faster |
| Controller action | 9 of 2,708 (0.3%) | 19.1 s | 2.7 s | 7.0× faster |
| Test file | 12 of 2,708 (0.4%) | 19.1 s | 2.5 s | 7.7× faster |
| Template | 14 of 2,708 (0.5%) | 19.1 s | 3.4 s | 5.5× faster |
| Stylesheet (the tests that read it) | 18 of 2,708 (0.7%) | 19.1 s | 3.5 s | 5.4× faster |
| Job | 20 of 2,708 (0.7%) | 19.1 s | 4.0 s | 4.8× faster |
| View helper | 120 of 2,708 (4.4%) | 19.1 s | 7.3 s | 2.6× faster |
| Method, same behaviour | 142 of 2,708 (5.2%) | 19.1 s | 6.8 s | 2.8× faster |
| Planted bug in a method | 205 of 2,708 (7.6%) | 19.1 s | 6.8 s | 2.8× faster |
| Method nearly every request runs | 1,031 of 2,708 (38%) | 19.1 s | 14.7 s | 1.3× faster |
| Test settings (runs everything) | 2,708 of 2,708 (100%) | 19.1 s | 18.8 s | the same |
| Planted bug in a lambda scope | 2,708 of 2,708 (100%) | 19.1 s | 19.4 s | the same |
| Constant in the main model | 2,708 of 2,708 (100%) | 19.1 s | 19.6 s | the same |
<!-- /changes:fizzy -->

How to read it:

- **The floor is about 2.3 s.** That is Rails starting, plus the six tests Fizzy skips, which
  always run (a test that skips itself while being recorded may not skip in an ordinary run).
  No selection can go below it.
- **Most changes inside one method of a model, controller or job, or to a template, run a few
  dozen tests** and finish in 3 to 7 s.
- **A stylesheet runs the 12 tests that read it** (and the six that always run): the first test
  to render a page in each of the twelve test processes. Before Pitstop noted which files tests
  read, it ran nothing for a stylesheet.
- **The more of the app a method is part of, the less there is to skip.** One that runs on nearly
  every request runs over a thousand tests.
- **Code that runs when a file loads runs everything.** The constant in the `Card` model and the
  one-line scope are examples: no test is linked to such code, and any test may depend on it
  (see [the README](../README.md#code-that-runs-when-a-file-loads)).
- **A settings file runs everything**, and takes as long as the whole suite, because Pitstop
  can't tell what a setting affects.

### RuboCop

<!-- changes:rubocop -->
| What changed | Tests run | Whole suite | With Pitstop | Difference |
|---|---|---|---|---|
| Comment only (the specs that read the file as text) | 34 of 36,505 (0.1%) | 185 s | 34.9 s | 5.3× faster |
| Method, same behaviour | 80 of 36,505 (0.2%) | 185 s | 38.3 s | 4.8× faster |
| Planted bug in a cop | 82 of 36,505 (0.2%) | 185 s | 38.3 s | 4.8× faster |
| Output formatter | 597 of 36,505 (1.6%) | 185 s | 66.0 s | 2.8× faster |
| Spec file | 710 of 36,505 (1.9%) | 185 s | 11.4 s | 16× faster |
| Badly formed changelog entry (the changelog's specs catch it) | 717 of 36,505 (2.0%) | 185 s | 11.2 s | 16× faster |
| Command line | 857 of 36,505 (2.3%) | 185 s | 97.1 s | 1.9× faster |
| Planted bug in a shared mixin | 1,196 of 36,505 (3.3%) | 185 s | 48.2 s | 3.8× faster |
| Method every cop run goes through | 33,466 of 36,505 (92%) | 185 s | 169 s | 1.1× faster |
| Default settings (runs everything) | 36,505 of 36,505 (100%) | 185 s | 190 s | the same |
<!-- /changes:rubocop -->

How to read it:

- **Every run here includes eight tests it shouldn't need, and they take about 10 s.** Five of
  RuboCop's tests fail in this container whatever runs them: it has no `ps` command, it runs
  as root, and its Bundler prints a warning those tests don't expect. Pitstop always runs the
  tests that were failing or pending when the map was made, so every run includes those five
  and three pending ones, and they are slow.
- **A comment in a cop runs 34 tests and takes 35 s.** No code changed, but 26 specs read
  RuboCop's own source files as files: its result cache makes a checksum of them, and the
  specs that run RuboCop as a program or start its server go through that. They are slow
  tests. Before Pitstop
  noted which files tests read, this row ran only the eight above.
- **A spec file, or a changelog entry, runs about 700 tests in 11 s.** RuboCop has one spec file
  whose tests read every other spec file and every changelog entry. The changelog entry in
  this list is badly formed, and that spec fails on it (see
  [Files that tests read](#files-that-tests-read)).
- **A change inside one cop runs 80 tests and takes 38 s.** Nearly all of that is the 34
  tests of the row above, which any change to a cop's file runs. The tests that ran the
  changed method take a few seconds. This row used to run 854 tests and take 99 s: RuboCop's
  command-line specs each run every cop over some code, and they were recorded a whole spec
  file at a time, so a change to any cop picked all of them. They are now recorded one by one
  (see [What recording costs](#what-recording-costs)), and only those whose code reached the
  changed method are picked.
- **A method every cop run goes through runs 92% of the tests**, and saves almost nothing.

### Dead Heat

<!-- changes:deadheat -->
| What changed | Tests run | Whole suite | With Pitstop | Difference |
|---|---|---|---|---|
| Comment only | none | 11.5 s | 0.2 s | 68× faster |
| Docs only | none | 11.5 s | 0.2 s | 68× faster |
| Planted bug in the verdict | 22 of 95 (23%) | 11.5 s | 12.7 s | 11% slower |
| Planted bug in a method | 24 of 95 (25%) | 11.5 s | 12.8 s | 11% slower |
| Method, same behaviour | 37 of 95 (39%) | 11.5 s | 12.8 s | 12% slower |
<!-- /changes:deadheat -->

Dead Heat is here because it gains nothing, and it's worth seeing why. Its suite is short, and
almost all of its time goes to a few tests that start whole Rails apps. A change to nearly any
file runs those tests, so the selection has a quarter to two fifths of the tests and over nine
tenths of the time, and Pitstop's own second of overhead makes the run slightly slower than the
whole suite.
A docs or comment change still finishes in a fifth of a second.

## Real commits

One change at a time shows what is possible. Real commits show what you get, because many real
commits are not small changes to one method: they update a library, edit a settings file or touch
only docs.

- **What was done:** each project's most recent commits were taken in order, and at every one
  both `pitstop run` and the whole suite were timed.
- **What is compared:** the two totals, which is the test time a developer or a CI job would
  have spent on those commits with Pitstop and without.
- **What it shows:** a saving of 37% on Fizzy and 26% on RuboCop, held down by the commits
  where Pitstop ran everything. The summary tables say how many commits fell into each group, and the lists
  under them say why.

For each commit, oldest first:

1. The map is the one recorded at the commit before it, as a CI job on the main branch would
   leave it.
2. At the commit, `pitstop run` and the whole suite are both timed (taking turns at going first).
3. The commit is recorded in turn. That recording also says which tests fail at the commit, so a
   test that started failing there and that Pitstop didn't pick would show up as a miss.

No settings file was written for either project: this is Pitstop as installed.

### Fizzy

<!-- replay:fizzy -->
|  | Fizzy |
|---|---|
| Commits replayed | 29 (2026-11-09 to 2026-11-20) |
| Commits that changed nothing a test can be affected by: Pitstop ran no tests, or only the few that always run | 7 of 29 |
| Commits where Pitstop ran some of the tests | 6 of 29, half of them under 1.1% of the tests |
| Commits where Pitstop ran everything (the reasons are listed below) | 16 of 29 |
| The whole suite at every commit, added up | 10.4 min |
| `pitstop run` at every commit, added up | 6.6 min (37% less) |
| `pitstop run`'s time as a share of the whole suite's, averaged over the commits | 63% |
| `pitstop record`, as a multiple of a plain run | 1.19× |
| Tests that started failing at one of these commits | 0 |
| ... of those, not picked by Pitstop | 0 |
<!-- /replay:fizzy -->

What the 29 commits were:

- **7 changed nothing a test can be affected by** (CI and deploy settings, a pinned tool
  version). Pitstop ran Fizzy's six always-run tests, in 2.5 s.
- **6 changed the inside of methods, templates or tests**, one of them also adding a method
  under a name nothing used before. Pitstop ran between 9 and 132 tests, in 3 to 8 s.
- **16 ran everything:**
  - Ten were library updates (`Gemfile.lock`, `Gemfile`).
  - Two edited settings files. For `config/puma.rb` that was the right call: Fizzy has a test
    that loads it. Tests never load the other, `config/environments/development.rb`, and an
    `ignore` line in `.pitstop.yml` would let Pitstop skip it, but none was written here.
  - Four changed code that runs when a file loads: three added a Ruby file, one changed a line
    outside any method. Two of the three new files sit in a part of the app
    this build never loads, which Pitstop can't know about a file that didn't exist when the map
    was made.

A thirtieth commit, Fizzy's move to Ruby 4.0.10, couldn't be replayed, because one container has
one Ruby. Pitstop runs everything for it (`.ruby-version` changed).

On the timing: this suite keeps all twelve processor threads busy, and on a desktop in use it took
anywhere from 20 to 31 s depending on what else was running, while short runs stayed steady. A
busy stretch therefore flatters Pitstop. So each commit was timed two or three times, and each
side counts with its best time.

<details>
<summary>Every commit</summary>

<!-- commits:fizzy -->
| Commit | What it was | Pitstop picked | Whole suite | With Pitstop |
|---|---|---|---|---|
| `67305be` | Allow full-mark GC during request handling (#3327) | everything: config/puma.rb: app-wide file | 21.8 s | 21.0 s |
| `da4fb42` | Bump aws-sdk-s3 from 1.233.2 to 1.242.0 (#3325) | everything: Gemfile.lock: app-wide file | 22.3 s | 21.7 s |
| `f35c972` | Load the OAuth consent screen in full so Authorize can redire... | 39 of 2,708 tests | 22.1 s | 4.0 s |
| `9060119` | Log Cloudflare's visitor location as client.geo (#3324) | everything: saas/lib/fizzy/saas/client_geo_logging.rb: new Ruby file: it may be loaded by its name or its folder | 21.7 s | 21.9 s* |
| `4da897b` | Pin fizzy-mcp-server v0.2.7 (#3322) | only the 6 tests that always run | 23.3 s | 2.5 s |
| `be11c24` | Register read and write for a dynamic registration that names... | 132 of 2,708 tests | 21.9 s | 4.0 s |
| `09c479e` | Bump solid_queue from 1.7.0 to 1.7.2 (#3310) | everything: Gemfile.lock: app-wide file | 20.8 s | 22.1 s |
| `31a204d` | Bump tzinfo-data from 1.2026.5 to 1.2026.6 (#3277) | everything: Gemfile.lock: app-wide file | 20.2 s | 21.5 s |
| `8c97bf3` | Bump bootsnap from 1.26.0 to 1.26.1 (#3280) | everything: Gemfile.lock: app-wide file | 21.2 s | 21.2 s |
| `255e6db` | Bump mittens from 0.3.4 to 0.3.5 (#3278) | everything: Gemfile.lock: app-wide file | 21.3 s | 21.1 s |
| `fd2694c` | Bump the github-actions group across 1 directory with 4 updat... | only the 6 tests that always run | 21.7 s | 2.4 s |
| `4a3cd2f` | Bump surfguard from `71cac69` to `bcce49e` (#3309) | everything: Gemfile.lock: app-wide file | 20.8 s | 21.6 s |
| `0d47d00` | Bump aws-sdk-s3 from 1.232.1 to 1.233.2 (#3198) | everything: Gemfile.lock: app-wide file | 20.8 s | 21.7 s |
| `5ad7335` | End the connected apps preview in production (#3296) | only the 6 tests that always run | 22.9 s | 2.6 s |
| `0256005` | Pin fizzy-mcp-server v0.2.6 (#3316) | only the 6 tests that always run | 22.6 s | 2.4 s |
| `444464a` | Pin fizzy-mcp-server v0.2.5 (#3313) | only the 6 tests that always run | 22.5 s | 2.4 s |
| `caf08dd` | Drop the runner's MySQL server before installing system packa... | only the 6 tests that always run | 21.5 s | 2.5 s |
| `8e3c3d1` | Upgrade puma to 8.0.3 (#3311) | everything: Gemfile.lock: app-wide file | 20.3 s | 21.4 s |
| `44d60c1` | Bump msgpack from 1.8.5 to 1.8.7 (#3307) | everything: Gemfile.lock: app-wide file | 25.1 s | 24.0 s |
| `b08e794` | Merge pull request #3306 from basecamp/harden-webhook-delivery | everything: app/models/webhook.rb: code outside methods changed: it runs when the file loads | 21.2 s | 21.6 s* |
| `65d432e` | Merge pull request #3302 from basecamp/fix-board-involvement-... | 9 of 2,699 tests | 21.0 s | 3.0 s |
| `abfc4b4` | Merge pull request #3305 from basecamp/activities-deferred-join | 31 of 2,698 tests | 21.2 s | 4.9 s |
| `957830c` | Merge pull request #3286 from basecamp/bump-lexxy-1.0.4 | everything: Gemfile: app-wide file | 22.0 s | 22.1 s |
| `259c624` | Deliver FIZZY_REVIEWER_SIGN_IN_CODES to production (#3282) | everything: saas/test/lib/production_secrets_test.rb: new Ruby file: it may be loaded by its name or its folder | 21.8 s | 22.0 s* |
| `381a1d3` | Merge pull request #3299 from basecamp/fix/public-cache-signe... | 25 of 2,696 tests | 21.4 s | 6.0 s |
| `2de1de3` | Create missing webhook trackers on import (#3294) | 30 of 2,694 tests | 20.2 s | 7.5 s |
| `3cc736b` | Keep rich text attachments Action Text can't read (#3298) | everything: lib/rails_ext/action_text_content_unrecognized_attachments.rb: new Ruby file: it may be loaded by its name or its folder | 20.7 s | 20.8 s* |
| `be713c2` | Pin fizzy-mcp-server v0.2.4 (#3297) | only the 6 tests that always run | 20.1 s | 2.4 s |
| `ad2106e` | Redesign the OAuth consent, Connected apps and error screens ... | everything: config/environments/development.rb: app-wide file | 20.7 s | 21.2 s |

\* Not timed: when Pitstop runs everything, `pitstop run` is the whole suite plus the picking, so that is the time counted (the whole suite's time at that commit, plus the 0.2 s the picking took).
<!-- /commits:fizzy -->

</details>

### RuboCop

<!-- replay:rubocop -->
|  | RuboCop |
|---|---|
| Commits replayed | 8 (2026-11-20 to 2026-11-21) |
| Commits that changed nothing a test can be affected by: Pitstop ran no tests, or only the few that always run | 0 of 8 |
| Commits where Pitstop ran some of the tests | 3 of 8, half of them under 3.0% of the tests |
| Commits where Pitstop ran everything (the reasons are listed below) | 5 of 8 |
| The whole suite at every commit, added up | 25.9 min |
| `pitstop run` at every commit, added up | 19.3 min (26% less) |
| `pitstop run`'s time as a share of the whole suite's, averaged over the commits | 73% |
| `pitstop record`, as a multiple of a plain run | 1.49× |
| Tests that started failing at one of these commits | 0 |
| ... of those, not picked by Pitstop | 0 |
<!-- /replay:rubocop -->

All eight commits were small fixes to one or two cops: the cop, its spec, sometimes the
command-line autocorrect spec, and a changelog entry. Seven of them added a method, usually a
small helper for the fix.

- **Three ran some of the tests:** 652, 1,092 and 1,732 of about 36,400, in 40 to 58 s. Two
  of the three added helpers under names nothing used before.
- **Five ran everything.** Three changed a line outside any method. All five added a method
  under a name that was already a method somewhere:
  - For two it is `autocorrect_incompatible_with`, which every cop inherits. The new one really
    does replace the inherited one, for any test that runs that cop.
  - For the others it is a helper name that other cops also use (`removal_range`,
    `condition_range`). Pitstop knows that some class had a method of that name, not whether
    this class did, so it can't rule out a replacement.

Three things to keep in mind:

- **This is what a cautious rule costs on a project of small fixes.** Knowing which class had
  which methods, not only which names existed, would tell a helper from a replacement in the
  last group.
- **Each of the three commits carries several hundred tests for its changelog entry.** Every
  commit here adds one, and RuboCop has a spec that lists them all: its 540 to 670 tests are
  picked each time (see [Files that tests read](#files-that-tests-read)).
- **How many tests a commit picks depends on the recording it is asked from.** RuboCop runs its
  tests in a random order, and it works out a checksum of all its source files once, in
  whichever test needs it first. The tests read together with that one are all linked to
  every source file. At `a97adf3` that was 566 tests, at `bfac040` 29.
- **Each commit was timed once**, and the five that ran everything weren't timed again: their
  time is the whole suite's.

<details>
<summary>Every commit</summary>

<!-- commits:rubocop -->
| Commit | What it was | Pitstop picked | Whole suite | With Pitstop |
|---|---|---|---|---|
| `a97adf3` | Merge pull request #16403 from Starlexxx/fix_style_for_with_a... | 1,732 of 36,505 tests | 184 s | 57.6 s |
| `a8a8762` | Merge pull request #16471 from koic/fix_an_incorrect_autocorr... | 1,092 of 36,481 tests | 183 s | 54.2 s |
| `628648d` | Merge pull request #16470 from koic/fix_an_incorrect_autocorr... | everything: lib/rubocop/cop/style/raise_args.rb: RuboCop::Cop::Style::RaiseArgs.autocorrect_incompatible_with added: it may replace a method t | 201 s | 202 s* |
| `6effb6f` | Merge pull request #16469 from koic/fix_an_incorrect_autocorr... | everything: lib/rubocop/cop/style/redundant_initialize.rb: RuboCop::Cop::Style::RedundantInitialize#removal_range added: it may replace a meth | 196 s | 196 s* |
| `104e347` | Merge pull request #16468 from koic/fix_an_incorrect_autocorr... | everything: lib/rubocop/cop/style/data_inheritance.rb: RuboCop::Cop::Style::DataInheritance#end_line_kept? added: it may replace a method the  | 200 s | 200 s* |
| `5c1bba5` | Merge pull request #16425 from koic/fix_an_incorrect_autocorr... | everything: lib/rubocop/cop/lint/non_atomic_file_operation.rb: RuboCop::Cop::Lint::NonAtomicFileOperation#condition_range added: it may replac | 192 s | 193 s* |
| `8e01ebf` | Merge pull request #16416 from koic/fix_an_incorrect_autocorr... | everything: lib/rubocop/cop/lint/useless_assignment.rb: RuboCop::Cop::Lint::UselessAssignment.autocorrect_incompatible_with added: it may repl | 215 s | 215 s* |
| `bfac040` | Merge pull request #16415 from koic/fix_an_incorrect_autocorr... | 652 of 36,284 tests | 184 s | 40.0 s |

\* Not timed: when Pitstop runs everything, `pitstop run` is the whole suite plus the picking, so that is the time counted (the whole suite's time at that commit, plus the 0.4 s the picking took).
<!-- /commits:rubocop -->

</details>

## Files that tests read

A test can depend on a file without running a line of it. RuboCop has a spec that checks every
entry in `changelog/`. Rails reads each stylesheet the first time a page is rendered. While it
records, Pitstop notes which files each test opens, which folders it lists and which files it
checks for, and a change to such a file runs the tests that did
(see [the README](../README.md#files-a-test-reads)).

This section has two measurements:

- **What the stricter setting costs:** the replayed commits again, with
  `tests_after_readers: true`, next to the default.
- **Whether the default leaves failing tests out:** files that tests read, changed one at a
  time, with every failing test looked for among the picked ones.

**What the rule itself costs.** It shows in RuboCop's history, as said above: several hundred
more tests on each commit that picks some of the tests. On Fizzy no replayed commit picks
differently.

**The stricter setting.** By default only the tests that opened the file run. A test that uses
what an earlier test read and kept in memory isn't linked to the file, and is left out.
`tests_after_readers: true` in `.pitstop.yml` also runs every test that ran after a reader in
the same process. The replayed commits, asked and timed again with it:

<!-- after-readers -->
|  | Commits that pick differently | `pitstop run`, every commit, by default | ... with `tests_after_readers` | Tests run at those commits by default | ... with `tests_after_readers` |
|---|---|---|---|---|---|
| Fizzy, 29 commits | 0 of 29 | 6.6 min (37% less) | 6.6 min (37% less) |  |  |
| RuboCop, 8 commits | 3 of 8 | 19.3 min (26% less) | 22.2 min (15% less) | 652, 1,092, 1,732 | 24,489, 12,804, 26,933 |
<!-- /after-readers -->

- **RuboCop loses nearly half of its saving: 15% instead of 26%.** Its suite runs in one
  process, so "after the spec that reads the changelog" is whatever happened to run after it
  when the map was recorded: 24,489 and 26,933 tests at two of the commits, 12,804 at the
  third.
- **On Fizzy none of the 29 commits changes.** A change to a stylesheet or a script would:
  among the planted changes below, an emptied stylesheet picks 18 tests by default and 2,617 of 2,708 with the
  setting, because the first test to render a page in each of the twelve processes reads them.
  A newly added stylesheet, script or image (asked for, not run) picks 18 to 22 tests by
  default and 2,538 with the setting. Before this rule Pitstop ran nothing for any of these.

**Does the default leave failing tests out?** Files that tests read were changed one at a
time: emptied, deleted, or joined by a new file in a folder that tests had listed. Where
Pitstop ran everything nothing can be left out, so those changes were only counted. For the
rest the whole suite ran, and every test it failed was looked for among the picked ones, under
both settings:

<!-- read-files -->
| Files changed | Ran everything (not checked) | Ran some tests (checked) | ... broke no test | ... broke a test | Tests that failed | ... left out by default | ... left out with `tests_after_readers` | Tests picked by default (median) | ... with `tests_after_readers` (median) |
|---|---|---|---|---|---|---|---|---|---|
| Fizzy | 136 | 40 | 40 | 0 | 0 | 0 of 0 | 0 of 0 | 18 | 2,651 |
| RuboCop | 18 | 12 | 5 | 7 | 14 | 0 of 14 | 0 of 14 | 26 | 35,855 |
<!-- /read-files -->

- **RuboCop:** all twelve were changelog entries. The seven that were emptied each failed two
  checks of the changelog spec, 14 failing tests in all, and the default picked every one (it
  ran 26 tests each time). The four deleted and the one added broke nothing. (This page used
  to say 35 failing tests: see the correction under [Planted bugs](#planted-bugs).)
- **Fizzy:** none of the forty broke a test. They were stylesheets, scripts and images (34
  emptied, 6 added), which Fizzy's tests don't look into.
- **So the default left no failing test out, which says less than it seems.** The case the
  setting exists for, a test that uses what an earlier one read, didn't come up in either
  project. It does in Pitstop's own tests: a test built to do exactly that fails and is left
  out by default, and is picked with the setting.
- **One row of the change lists turned out to be this rule at work.** The changelog entry in
  RuboCop's list at the top of this page was meant to be well formed, and isn't: it links to
  the wrong site. Before this rule Pitstop ran nothing for it, and the run passed. Now it runs
  the changelog spec, which fails on that entry.

## What recording costs

`pitstop record` runs the whole suite with Ruby's coverage on, and reads the coverage after every
test. That is slower than a plain run.

- **What was done:** the whole suite and `pitstop record` were timed in turn, three times each
  (twice for RuboCop).
- **How to read a row:** "Cost" is the recording's time divided by the plain run's. At 1.19×, a
  suite that takes 100 s takes 119 s while it is being recorded.
- **What it shows:** recording adds a fifth to a half. It is paid once per commit on the main
  branch, not on every run.

<!-- recording -->
|  | Tests | Whole suite | `pitstop record` | Cost | Map file |
|---|---|---|---|---|---|
| Fizzy | 2,708 | 19.1 s | 22.7 s | 1.19× | 462 KB |
| RuboCop | 36,505 | 185 s | 275 s | 1.49× | 3,636 KB |
| Dead Heat | 95 | 11.5 s | 14.1 s | 1.23× | 100 KB |
<!-- /recording -->

- **Between 1.2 and 1.5 times a plain run.**
- **It was 1.3 to 1.8 until library code was left out of the count.** Ruby counts lines in
  every file it loads and hands all of them over at each read: the gems, the test framework
  and the test files as well as the project's own code, which is all the map keeps. The
  recorder now has Ruby compile those other files with coverage off. On Fizzy, recording the
  old way and the new way took turns three times next to a plain run: 30.6 s and 23.3 s at
  best, next to 19.0 s (1.61 and 1.23 times). Both ways give the same map. Recorded with
  RuboCop's tests in a fixed order, the 1.8 million links between a test and a file were the
  same, and the only lines that differed were in two `==` methods, which Ruby's hashes call or
  not depending on a seed that changes with every process.
- **RuboCop's tests are of two kinds, and each test file is recorded the way that suits it.**
  Most of the 36,505 test one cop on a few lines of code and take a few milliseconds. A few
  hundred run RuboCop whole and take a tenth of a second. Reading coverage after a tiny test
  costs as much as the test, so tiny tests are read once per test file, and every test of the
  file shares its lines. That used to be decided once for the whole run: reading after every
  test until it had cost more than half the tests' own time, then once per test file for the
  rest. When that moment came depended on the order the tests ran in, which RuboCop makes
  random, and once reading had got cheaper it showed: two recordings took 242 s and 372 s. Now
  the first three tests of each test file are read one by one, and the rest of the file
  together only if reading cost more than half of their time. Two recordings took 271 s and
  277 s, next to 187 s and 191 s for the plain suite.
- **That made RuboCop's map finer as well as steadier.** For each of the 6,896 methods of
  RuboCop's cops that some test runs, Pitstop was asked which tests a change inside it picks,
  from three maps of the same commit. Read once per test file throughout, the middle method
  picks 22% of the suite's test time. Read after every test, 12%, at 1.63 times a plain run.
  Read the new way, 12% as well, at 1.45 to 1.49.
- **Noting names and file reads costs little.** Besides the lines each test ran, the recorder
  notes the method names there are (for added methods) and the files tests read. Before
  library code was left out, the three versions of it timed in turn on Fizzy came to 1.61,
  1.65 and 1.70 times a plain run.
- **The map is small:** 0.5 MB for Fizzy, 3.6 MB for RuboCop.

The timings behind these points are in `bench/results/recorder-changes.json`.

## In CI

"Faster CI" and "faster tests" are the same measurement with four differences.

**1. Only the test step shrinks.** Checking out the code, installing gems and preparing the
database take as long as before. These are the two projects' own public CI jobs, as they ran in
November 2026:

| Project's own CI job | Whole job | Of which, the test step Pitstop could shorten |
|---|---|---|
| Fizzy, "Tests (SQLite)" | 168 to 216 s | 43 to 56 s (the rest is setup and browser tests) |
| RuboCop, "Spec - ubuntu 4.0" | 88 to 144 s | 81 to 121 s (its suite spread over the runner's processors) |

For Fizzy, a test step five times faster would shorten the job by about a fifth. For RuboCop the
test step is nearly the whole job.

**2. The main branch pays for the map.** Someone has to run `pitstop record`, and it is slower
than a plain run. The simple setup is: pull requests run `pitstop run`, the main branch runs
`pitstop record` in place of its plain test run. Then the question is how many times a pull
request's tests run before it merges, because every one of those runs saves time and the one
recording costs time. With the averages from the replays above:

<!-- ci -->
| Test runs on a pull request before it merges | Fizzy | RuboCop |
|---|---|---|
| 1 | 43.1 s → 39.2 s (9% less) | 6.5 min → 7.2 min (12% more) |
| 2 | 64.7 s → 52.8 s (18% less) | 9.7 min → 9.6 min (1% less) |
| 3 | 86.2 s → 66.3 s (23% less) | 13.0 min → 12.1 min (7% less) |
| 5 | 2.2 min → 1.6 min (28% less) | 19.4 min → 16.9 min (13% less) |
| 10 | 4.0 min → 2.7 min (32% less) | 35.7 min → 28.9 min (19% less) |
<!-- /ci -->

How to read it: the first number is the test time one merged pull request costs today (each of
its runs, plus the run on the main branch), the second is the same with Pitstop. Nothing was
run for this table. It is worked out from three numbers of the replay above:

| Fizzy, on average over the 29 commits | Seconds |
|---|---|
| The whole suite | 21.55 |
| `pitstop run` (37% less) | 13.58 |
| `pitstop record` (1.19 times the whole suite) | 25.60 |

Take a pull request whose tests run once before it merges:

- **Today:** 21.55 s for its run, and 21.55 s for the run on the main branch after the merge.
  43.1 s in all.
- **With Pitstop:** 13.58 s for its run, and 25.60 s for the recording on the main branch.
  39.2 s in all.

The main branch pays 4 s more and the pull request's run saves 8 s, so the pull request is ahead
after one run, and each further run saves another 8 s.

- **On Fizzy a pull request is ahead from its first test run.** While recording still cost 1.83
  times a plain run there, it was 39.4 s: 18 s more than a plain run, where each run saves 8 s.
  One run left the pull request 10 s behind, two left it 2 s behind, and the third put it
  ahead. (Those three figures are worked out from the 1.83, not measured again.)
- **On RuboCop a pull request whose tests run once comes out behind.** The recording takes
  about 95 s longer than a plain run, and a run saves about 50 s. It breaks even at the second
  run and is ahead from the third.
- **The more often a pull request is pushed to, the closer the saving gets** to what the replay
  showed.

So the claim these numbers support is about the test step of pull requests that get several
pushes, not "CI is N times faster".

**3. The map has to be fresh.** The map says which tests ran which lines at one commit, and
Pitstop compares your code with that commit. So everything merged since the recording counts
as part of your change. An example: the map is from Monday, a library was updated on Tuesday,
and on Wednesday you change one method. Pitstop sees a library update and a changed method, and
a library update runs everything.

It is tempting to record less often (nightly, say) and spread the cost over a day's merges.
That stays correct, but this is what it does to the selection. No tests were run for this
table: it asks Pitstop what it would pick at each replayed commit with an older map, and adds
up the picked tests' share of the suite's test time. (Fizzy has one commit more here than in
the replay: its Ruby upgrade couldn't be timed, but it can be asked about.)

<!-- stale -->
| The map is from | Fizzy: ran everything at | Fizzy: test time picked, on average | RuboCop: ran everything at | RuboCop: test time picked, on average |
|---|---|---|---|---|
| the commit before (recorded at every commit) | 16 of 29 commits | 56% | 5 of 8 commits | 72% |
| 2 commits before | 23 of 28 commits | 83% | 6 of 7 commits | 90% |
| 3 commits before | 25 of 27 commits | 93% | 6 of 6 commits | 100% |
| 5 commits before | 25 of 25 commits | 100% | 4 of 4 commits | 100% |
| 10 commits before | 21 of 21 commits | 100% | - | - |
<!-- /stale -->

How to read it: the first row is the replay above, with the map from the commit before. Each
row below it uses an older map for the same commits.

The map goes stale fast. A commit that runs everything, anywhere between the recording and the
pull request, runs everything for the pull request too, and over half of these projects'
commits are of that kind. On Fizzy a map from two commits back ran everything at 23 of 28
commits; on RuboCop at 6 of 7. Record at every merge, or the map is worth little. In CI that
takes no extra step: the main branch's test job records the map as it runs the tests
([the workflow](../docs/ci.md)).

**4. Picking is not the cost.** Reading the map and deciding what to run took 0.2 s on Fizzy and
0.4 s on RuboCop's 36,505-test map.

## Did it miss anything?

Speed is only worth having if a failing test is never skipped. Pitstop misses when the whole
suite fails and `pitstop run` passes, or when `pitstop run` fails but one of the failing tests
was not among the ones it picked. The checks below look for both.

### Planted bugs

- **What was done:** one small bug at a time was put on a line that ran while the map was
  recorded. Then `pitstop run` ran, and the whole suite ran.
- **What is compared:** the tests the whole suite failed, against the tests Pitstop picked.
  Every failing test has to be among the picked ones. A run that fails thanks to one picked
  test while another failing test was left out doesn't count as caught.
- **What it shows:** whether Pitstop leaves out a test that matters, for changes nobody chose
  with Pitstop in mind.

The bugs were of two kinds:

- **Inside methods:** `==` for `!=`, `&&` for `||`, `if` for `unless`, `true` for `false` and
  the like, each in a different method.
- **Outside methods**, in code that runs when a file loads: a constant's value changed, a
  setting flipped (`presence: true`), a line taken out (`validates ...`, `include ...`,
  `before_action ...`).

<!-- planted-bugs -->
| Where the bugs were planted | Planted | No test notices (the whole suite passes) | The whole suite fails | ... and `pitstop run` fails too | Failing tests that Pitstop didn't pick |
|---|---|---|---|---|---|
| Fizzy, inside methods | 40 | 4 | 36 | 36 of 36 | 0 of 2,431 |
| Fizzy, outside methods | 40 | 17 | 23 | 23 of 23 | 0 of 6,761 |
| RuboCop, inside methods | 20 | 3 | 17 | 17 of 17 | 0 of 18,454 |
| RuboCop, inside methods a real commit added | 6 | 1 | 5 | 5 of 5 | 0 of 24 |
<!-- /planted-bugs -->

How to read a row, taking the first: of the 40 bugs planted inside Fizzy's methods, no test
notices 4. The whole suite passes with them too, so they are gaps in Fizzy's own tests and say
nothing about Pitstop. The whole suite fails for the other 36, and `pitstop run` failed for all
36. Those bugs broke 2,431 tests between them, and none of the 2,431 was left out.

The last column counts failing tests the map knows: those are the ones Pitstop chooses among.
Another 41 tests failed that the map has no entry for. Such a test runs when its test file is
new or changed (the file then runs whole), or when everything runs. These 41 can't be looked
for by name:

- **3 in Fizzy.** One bug makes the app think its database isn't SQLite. Three MySQL tests
  that are only there in that case then failed. Pitstop ran everything for that bug, so they
  ran.
- **38 in RuboCop's last row.** That check uses the map of the commit before, which can't
  know the tests the commit added or moved. So the count was compared: for each of the five
  bugs, `pitstop run` failed the same number of tests as the whole suite (7, 7, 31, 11 and
  31, the five that always fail included). This compares counts, not names (see
  [In methods that real commits added](#in-methods-that-real-commits-added)).

- **Fizzy, inside methods.** Pitstop picked between 9 and 801 of the 2,708 tests, and for two
  bugs it ran everything. 30 of the 36 showed up as a failing run within 5 seconds, and 33
  within 10, against 19 seconds for the whole suite. One bug made a test hang; the run's
  ten-minute limit counted that as a failure, and no failing test could be named for it.
- **RuboCop, inside methods.** Of 20 bugs, the whole suite fails for 17, and `pitstop run`
  failed for all 17. For sixteen of them it picked between 40 and 674 of the 36,505 tests and
  took 35 to 58 s (thirteen of them under 46 s), against 185 s for the whole suite. For the
  last, in a method most cops report through, it picked 31,768. The 17 bugs broke 18,454
  tests between them (18,234 of them that last bug's), none left out. The five tests that
  fail in this container whatever runs are not counted among them.
- **Fizzy, outside methods.** Of 40 bugs, the whole suite fails for 23, and so did
  `pitstop run`. Pitstop ran everything for each, so none of the 6,761 tests they broke could
  be left out. This row is here because it once failed: before the first fix listed under
  [Bugs this found in Pitstop](#bugs-this-found-in-pitstop), 6 of 23 such bugs had failing tests
  left out, and for one of the six `pitstop run` passed.

**A correction to RuboCop's rows.** Until 30 November they claimed more than had been checked.

- **What was wrong:** RSpec names a failed test by its line (`rspec ./spec/x_spec.rb:12`) or,
  where several tests share a line, by an id in quotes (`rspec './spec/x_spec.rb[1:3:2]'`).
  The script that looks for each failing test among the picked ones read only the first form.
  So about half of RuboCop's failing tests had never been looked for.
- **A wrong number that came from it:** this page said 35 changelog tests had failed and all
  35 had been picked. Those were the five tests that fail in this container whatever runs,
  counted once for each of seven changes. The real failures, two for each change, are named
  by id and hadn't been read.
- **A second, smaller gap:** the map files each test under a file and a line, and several
  tests can share one place (a shared example keeps the line it has in its own file; 2,583
  places in RuboCop's map hold more than one test). The script kept one test for each place,
  so a failure named by its line could be matched to the wrong test. For the widest bug that
  happened to 1 of 18,239 failures.
- **What was done:** the script reads both forms now, takes every test a shared place
  holds, and no longer counts the five. RuboCop's checks were run again after the first
  fix, and all four rows of the table above after the second. The same bugs were caught, and
  with every failing test looked for, none was left out. Fizzy's numbers came out as they
  were.
- **How the reading is checked now:** for each bug the script stores two numbers, the
  failures it read and the failures the suite's own summary line counts
  (`... 18239 failures`). `bench/report.rb` warns if they ever differ. They agree for every
  bug in the four rows above whose run printed that line: 75 of the 81. The other six
  printed none: one test hung and the run was stopped, and five bugs stop Fizzy's suite
  before any test runs. `pitstop run` failed for all six.

### In methods that real commits added

A method added under a name nothing used before is the
one kind of code that runs on loading which Pitstop narrows, so it has a check of its own
(`bench/e2e/added.rb`). At each replayed commit where Pitstop narrowed an added method, a
small bug was planted inside that method, with the map of the commit before, as in the
replay. Then `pitstop run` ran, and the whole suite. Two of RuboCop's commits had such
methods, three each. Five of the six bugs make the whole suite fail, and `pitstop run` failed
for all five (it had picked 626 and 1,708 of about 36,400 tests). Three of the five broke 24
tests the map knows, and all 24 were among the picked. The five also failed 38 tests that map
has no entry for (2, 2, 17, 3 and 14). Those can't be looked for by name, so the script compares
counts: `pitstop run` failed exactly as many tests as the whole suite for all five. The other two were caught only by tests
their own commit added: those aren't in the map of the commit before, and run because their
spec file changed. The sixth is caught by no test. Fizzy's one such commit added a method with no place in it for
one of these small bugs. Six bugs are a small check: they show the rule working on real added
methods, not how often it could fail.

### Real commits, and every run

**Real commits.** Every replayed commit was also run whole, so a test that started failing at a
commit and wasn't picked would have shown up. None did, but that says little: no test started
failing at any of these commits, because both projects keep their main branch passing. The
planted bugs are the check that counts.

**Every run checks itself.** `pitstop run` counts the tests that ran against the tests it picked
and fails if any is missing.

### Bugs this found in Pitstop

**Four bugs in Pitstop turned up while this page was being measured**, all fixed, each with a
test:

- **A failing test could be skipped.** A change outside any method (a constant, a `validates`)
  picked "every test that ran the file". That code runs when the file loads, before the tests,
  so a test that depends on it needn't have run a line of the file: a constant in one file read
  by a method in another picked no test at all, and `pitstop run` passed while the whole suite
  failed. An added method, a new Ruby file and a one-line method had the same hole. They all run
  everything now. (pytest-testmon has the same gap: its
  [issue 191](https://github.com/tarpas/pytest-testmon/issues/191), which its maintainer calls
  "quite a fundamental limitation".)
- Fizzy has two test files that open the same test class. Pitstop filed one of their tests under
  the wrong file, and a run stopped with "1 selected test didn't run". The check above did its
  job: the run failed instead of passing with a test missing.
- One replayed commit changed a browser test under `test/system`. `bin/rails test` leaves that
  folder out, but Pitstop named the changed file, so it ran two browser tests the whole suite
  never runs, and they failed for want of a browser. Pitstop now leaves such a file out and says
  so. (That commit was replayed again after the fix.)
- A project's own `global` pattern lost to the built-in rule that docs are ignored, so the advice
  at the end of this section would have done nothing. A project's own patterns now come first.

**Two more were found later by reading the rules against their own reasoning**, not by a
measurement, and no planted bug above would have shown either. Both let a failing test be
skipped, and both are fixed, each with a test that fails on the code before:

- **Code that the test framework runs once for many tests.** With RSpec recorded test by test,
  the lines a nested group's `before(:all)` ran were filed under the one test that ran next. The
  lines a `before(:suite)` hook ran were dropped, and so were those of the last spec file's
  `after(:all)`. A change to code that only such a hook runs picked one test, or none, and
  `pitstop run` passed while the whole suite failed. Those lines now go to every test of the
  spec file, or count as starting the app (which runs everything). The same for what a Rails
  parallel worker runs as it starts (`parallelize_setup`). RuboCop's numbers on this page were
  measured with the fix in place.
- **A class that is told of every method added to it** (its own `method_added`, the way a
  command-line library turns each method into a command). A method added to such a class under
  a brand-new name picked only the tests that ran the class's file, and the test of the list of
  commands needn't be one of them. Such classes are noted while recording, and a method added
  to one runs everything.

### What can still be missed

Pitstop follows Ruby code, the templates Ruby's coverage sees,
and the files Ruby code opens while the tests run. For any other file it runs everything, with
four kinds it assumes can't break a test unless a test read them: docs, CI and deploy
settings, the scripts in `bin/` and `script/`, and files only a browser uses (CSS, JavaScript,
images). What that leaves:

- **A test that uses what an earlier test read**, without opening the file itself. Left out by
  default, picked with `tests_after_readers: true` (see
  [Files that tests read](#files-that-tests-read)).
- **A test that uses what an earlier test worked out and kept** (`@rates ||= build_rates`). Only
  the test that asked first ran `build_rates`, so only that one is linked to it. No setting
  covers this, and the planted bugs didn't look for it: they count a bug as caught when the
  run fails, and for the 40 outside methods Pitstop ran everything. With the two-test example
  in [the README](../README.md#what-it-can-still-miss), `pitstop run` passes and the whole suite
  fails.
- **A test that expects a call to be refused for its number of arguments.** It never runs a
  line of the method, so a change to the method's parameters doesn't pick it.
- **A file opened by something that isn't Ruby:** a test that runs `git ls-files` or `cat`, or
  a gem that reads files in its own C code. Pitstop doesn't see those reads.
- **Tests that drive a browser.** They depend on CSS and JavaScript in ways no read shows.
  Fizzy's browser tests are a separate command, and weren't recorded or measured here. Run
  tests like that whole.
- **A new method reached by a name built at run time** (`public_send("on_#{kind}")`), when
  that name appears nowhere in the project. See
  [What Pitstop picks](../docs/what-it-picks.md#code-that-runs-when-a-file-loads).

For a file of the second kind, list it under `global` in `.pitstop.yml`, so a change to it
runs everything. And whatever a pull request's run left out is run when the map is recorded
again at the merge: that run is the whole suite.

## What other tools publish

Most tools of this kind publish no measurements at all. Where there are numbers, this page
follows the same method:

- **[Ekstazi](https://users.ece.utexas.edu/~gligoric/papers/GligoricETAL15Ekstazi.pdf)** (Java,
  2015) is the study most others copy. It replayed 615 revisions of 32 projects, 20 or so per
  project, and for each revision timed the developers' own test command three ways: everything,
  the selection, and the selection while collecting. Running the selection took 53% of running
  everything on average, 68% with collecting included, and it was slower than running everything
  on some suites shorter than a minute.
- **[STARTS](https://www.cs.cornell.edu/~legunsen/pubs/LegunsenETAL17STARTS.pdf)** (Java, 2017)
  picked 35% of tests and took 81% of the time of running everything.
- **[pytest-testmon](https://testmon.org/)** (Python) and
  **[Crystalball](https://github.com/toptal/crystalball)** (Ruby) publish no numbers.
- **Tools that predict** which tests are likely to fail (rather than work out which can be
  affected) report how many real failures the prediction would have caught, because they are
  expected to miss some. Pitstop is not that kind: when it can't tell, it runs everything.

Like Ekstazi, a selection on a short suite can be slower than the suite (Dead Heat above).

## What these numbers don't show

- **Other machines.** Every time here comes from one desktop. The shares of tests picked don't
  depend on the machine; the seconds do.
- **Other projects.** Three projects, and only two of them are other people's. How much a
  project gains depends on how its tests are built: many small tests gain a lot, a few broad
  slow tests gain little.
- **A long history.** The replays cover 29 Fizzy commits and 8 RuboCop commits, enough to see
  the mix, not enough for a precise average.
- **RuboCop's own parallel runner.** Its CI spreads the suite over several processes with
  `rake spec`. Both sides here run `bundle exec rspec` in one process.

## Run it yourself

Everything runs in the containers from `compose.yaml` (the scripts delete `/work` and change
git's global settings, so they refuse to run anywhere else). Clone the projects into
`bench/apps/` first.

```sh
# one change at a time, three rounds, numbers into bench/results/
docker run --rm --memory=8g -e ROUNDS=3 -e RECORDS=3 -e OUT=/pitstop/bench/results/fizzy-changes.json \
  -v "$PWD:/pitstop" -v pitstop_bundle4:/usr/local/bundle pitstop-dev4 sh /pitstop/bench/e2e/fizzy.sh

# the last 6 commits, one by one, keeping each commit's map
docker run --rm --memory=8g -e OUT=/pitstop/bench/results/fizzy-replay.jsonl -e MAPS=/pitstop/bench/out/maps/fizzy \
  -v "$PWD:/pitstop" -v pitstop_bundle4:/usr/local/bundle pitstop-dev4 sh /pitstop/bench/e2e/fizzy.sh replay 6

# the same commits timed once more, from the kept maps (add -e RETIME=1 to the line above)

# 40 planted bugs
docker run --rm --memory=8g -e OUT=/pitstop/bench/results/fizzy-mutants.jsonl \
  -v "$PWD:/pitstop" -v pitstop_bundle4:/usr/local/bundle pitstop-dev4 sh /pitstop/bench/e2e/fizzy.sh mutants 40

# 40 bugs planted outside methods, with every failing test checked (add -e WHERE=outside to the line above)

# 40 changes to files that tests read (add -e WHERE=read, and another results file)

# after a change to what Pitstop picks: ask it again at each replayed commit (no tests run)
ruby bench/e2e/reselect.rb bench/apps/fizzy bench/out/maps/fizzy bench/results/fizzy-replay.jsonl --save

# the same with `tests_after_readers: true`, on a copy of the results (AFTER_READERS=1 also works with -e RETIME=1)
AFTER_READERS=1 ruby bench/e2e/reselect.rb bench/apps/rubocop bench/out/maps/rubocop bench/results/rubocop-replay-after-readers.jsonl --save

# what older maps would pick (no tests run, no container needed)
ruby bench/e2e/stale.rb bench/apps/fizzy bench/out/maps/fizzy bench/results/fizzy-replay.jsonl bench/results/fizzy-stale.json

ruby bench/report.rb   # rewrites the tables on this page from bench/results/
```

`rubocop.sh` takes the same forms. The numbers behind every table are in `bench/results/`.

Fizzy runs only on the Ruby version in its `.ruby-version`. Its 24 commits before the move to
Ruby 4.0.10 were replayed in an image built from `docker/dev.Dockerfile` with
`RUBY_VERSION=4.0.9`, with `-e UNTIL=<the last commit on that Ruby>`.
