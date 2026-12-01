# Pitstop

Runs only the tests your change can affect, for Ruby and Rails. Work in progress.

Your suite has 2,184 tests and you changed one method. Pitstop knows which tests ran that method
the last time the whole suite ran, so it runs those 37 and skips the rest:

```
$ pitstop run
Pitstop: map from a1b2c3d, 2184 tests
  app/models/cart.rb  Cart#total changed  → 37 tests
Running 37 of 2184 tests (1.7%)
...
Pitstop: ran 37 of 37 selected tests
```

It works with Minitest (5 and 6, including Rails' parallel workers) and RSpec, and needs Ruby 3.2+.

## How it works

Three steps. The first is done once for each commit on your main branch, usually by CI:

1. **Record.** `pitstop record` runs your whole suite with Ruby's coverage switched on, and
   after each test notes which lines of your code that test ran. The result is the **map**,
   one small file. Written out, a piece of it says:

   ```
   app/models/cart.rb
     lines 12-16   ran in CartTest#test_total, CheckoutTest#test_pays and 35 more tests
     lines 18-20   ran in CartTest#test_empty and 4 more tests
   ```

2. **Compare.** `pitstop run` asks git what changed since the commit the map was recorded at,
   and reads the old and the new version of each changed file to see which methods the change
   is inside. Say you edited line 14 of `cart.rb`: that is inside `Cart#total`, lines 12 to 16.
   (A change to comments or blank lines counts as no change.)

3. **Pick.** The 37 tests that ran lines 12 to 16 are the ones that ran `Cart#total`, so they
   are the ones your edit can affect. Those run. The other 2,147 never reached the method, and
   are skipped.

Two things follow from this, and they explain most of the numbers below:

- **When the map can't answer, everything runs.** Some changes can break tests that never ran
  the changed line: a constant, a library update, a settings file. Pitstop doesn't guess for
  those. It runs the whole suite and names the file and the reason. This is why a project's real
  commits save less than single small changes do.
- **The map is a picture of one commit.** Everything between that commit and your code counts
  as changed: your own edits, and whatever other people merged in between. A map a few commits
  old therefore picks more and more, and once a library update sits in between it picks
  everything. So the map is recorded again at every merge to the main branch
  ([In CI](#in-ci) shows how).

## How much faster

Measured on two open-source projects. Every time below is the whole command from start to
exit, starting the app included, next to the project's normal test command on the same machine.

### After one small change

[Fizzy](https://github.com/basecamp/fizzy) is a Rails app with 2,708 tests. Its whole suite
takes 19 seconds.

| You changed | Tests run | Whole suite | `pitstop run` |
|---|---|---|---|
| The inside of one controller action | 9 | 19.1 s | 2.7 s |
| One template | 14 | 19.1 s | 3.4 s |
| A stylesheet | 18 | 19.1 s | 3.5 s |
| The inside of one model method | 142 | 19.1 s | 6.8 s |
| The inside of a method nearly every request runs | 1,031 | 19.1 s | 14.7 s |
| A constant, or a settings file | all 2,708 | 19.1 s | 19 s |

- **The fewer tests reach the changed code, the faster the run.** A controller action is run by
  9 tests, a method on nearly every request by 1,031.
- **No run goes below about 2.3 s.** That is Rails starting, plus six tests that always run,
  which is why 9 tests take 2.7 s.
- **The last row is the "can't answer" case:** everything runs, and takes as long as before.

[RuboCop](https://github.com/rubocop/rubocop) has 36,505 tests, which take 185 seconds. A
change inside one cop (one of its checks) runs 80 tests and takes 38 seconds. The tests that
ran the changed method take a few seconds of that. The rest goes to 34 slow tests that any
change to a cop's file runs, because they read RuboCop's own source files or always run.

### Over a project's real commits

Single changes show the best case. To see what a project would get day to day, its most recent
commits were replayed one by one. At each commit the map was the one recorded at the commit
before, which is what CI on the main branch would have left.

| | Fizzy, 29 commits | RuboCop, 8 commits |
|---|---|---|
| The whole suite at every commit | 10.4 min | 25.9 min |
| `pitstop run` at every commit | 6.6 min (37% less) | 19.3 min (26% less) |
| Commits that ran only the few tests that always run | 7 | 0 |
| Commits that ran some of the tests | 6 (9 to 132 tests each) | 3 (652 to 1,732 tests each) |
| Commits that ran everything | 16 | 5 |

The saving is smaller than in the first table because most real commits are not a change inside
one method:

- **Fizzy's 16 that ran everything:** ten were library updates, two changed settings files, and
  four changed code that runs when a file loads (see
  [below](#code-that-runs-when-a-file-loads)).
- **RuboCop's 5:** each added a method under a name that was already a method somewhere, so it
  may be replacing one the tests relied on.
- **Fizzy's 7 with almost nothing to run** changed only CI and deploy settings, and finished in
  2.5 s.

### Does it skip a test that would have failed?

A faster run is worth nothing if it passes where the whole suite would fail. The check: plant
one small bug (`==` turned into `!=`, a `validates` line taken out), then run both the whole
suite and `pitstop run`. If the whole suite fails and `pitstop run` passes, Pitstop skipped a
test it needed.

| Where the bugs were planted | Planted | The whole suite fails | ... and `pitstop run` fails too |
|---|---|---|---|
| Fizzy, inside methods | 40 | 36 | 36 of 36 |
| RuboCop, inside methods | 20 | 17 | 17 of 17 |
| Fizzy, outside methods | 40 | 23 | 23 of 23 |
| RuboCop, inside methods that real commits added | 6 | 5 | 5 of 5 |

- **A bug the whole suite doesn't fail on is a gap in the project's own tests.** No test
  notices it either way, so it says nothing about Pitstop.
- **A failing run is not the whole check.** `pitstop run` could fail thanks to one test while
  another failing test was left out. So every failing test the map knows was looked for
  among the tests Pitstop picked: 27,670 in all, none left out. Another 41 failed that the
  map has no entry for, such as tests a commit had just added. Those run when their test
  file is new or changed, or when everything runs; they weren't looked for by name.
- **Files that tests read were changed the same way** (emptied, deleted, added). For 52 of
  those changes Pitstop ran some of the tests. 7 of the 52 made tests fail, 14 tests in all,
  and every one was picked.

### What it costs, and where it doesn't help

- **Recording is slower than a plain run:** 22.7 s where Fizzy's suite takes 19.1 (1.2 times),
  275 s where RuboCop's takes 185 (1.5 times).
- **It has to be recorded at every merge**, for the reason under [How it works](#how-it-works).
  Asked what it would pick from a map three commits old, Pitstop ran everything at 25 of
  Fizzy's 27 commits.
- **In CI, the main branch pays and pull requests save.** The main branch runs `pitstop record`
  where it used to run the tests, which on Fizzy takes about 4 s longer. Each test run on a
  pull request is about 8 s shorter. So a Fizzy pull request is ahead from its first test run.
  On RuboCop the recording takes about 95 s longer and a run saves about 50 s, so a pull
  request is ahead from its third run. These are sums of test time from the replay above, not
  a measured CI pipeline, and tests are only part of a CI job.
- **A suite whose time goes to a few broad, slow tests gains little.** A small gem whose tests
  start whole Rails apps gained nothing: nearly any change runs those tests.

How this was measured, every number, and what the numbers don't show:
[bench/RESULTS.md](bench/RESULTS.md).

## Install

Pitstop isn't published on RubyGems (so `gem install pitstop` would not get you this
project). Install it from a clone:

```sh
git clone https://github.com/liiran/pitstop
cd pitstop
gem build pitstop.gemspec
gem install ./pitstop-*.gem
```

That gives you the `pitstop` command. It needs Ruby 3.2 or newer and git. Its one dependency,
Prism, is installed with it. Pitstop doesn't go in your project's `Gemfile`: it starts your
test command from outside, and what it loads into the test process uses nothing but Ruby's
own libraries.

## How to use it

```sh
pitstop record          # run every test once, noting which code each test runs (the "map")
pitstop list --explain  # which tests your changes since then can affect, and why
pitstop run             # run only those
pitstop status          # how far your code has moved from the map, and what a run would do now
```

Record on your main branch (in CI, or yourself after pulling), then `pitstop run` as you work.
Changes are compared with the commit the map was recorded at, so committed and uncommitted
changes count the same, and so does everything merged since.

The test command is `bin/rails test`, `bundle exec rspec` (a project with `spec/` and no `test/`) or
`bundle exec rake test`. Pick another with `pitstop record -- <command>`, or in `.pitstop.yml`.

`pitstop status` runs nothing. It answers "is my map still good?" in three lines:

```
$ pitstop status
Map: of commit a1b2c3d (committed 2026-11-24, 3 days ago), 2184 tests
Your code: 2 commits past the map's, 5 files changed (1 not committed)
Next `pitstop run`: 41 of 2184 tests (1.9%)
```

When the last line says `all 2184 tests`, it gives the file and the reason, and recording
again at your current commit is what brings the short runs back.

### In CI

- **On your main branch:** run `pitstop record` instead of the plain test command. It runs every
  test (so main is always fully tested) and leaves `.pitstop/map.json.gz`. Keep that file for
  other jobs, as a cache or an artifact. Done at every merge, this is what keeps the map fresh:
  a pull request always finds a map of a recent main-branch commit, with no extra step.
- **On a pull request:** fetch main's map into `.pitstop/`, then `pitstop run --all-without-map`.
  With a map it runs the tests the change can affect. With none it can use (the first run, a
  cache that expired, a map from another version of Pitstop) it runs every test and says why.
  Without the flag, `pitstop run` stops with an error when there is no map.

The pull request's checkout needs the commit the map was made at (a full clone, not a shallow
one). If that commit is missing, Pitstop runs everything and says why.

A workflow for GitHub Actions to start from:

```yaml
# .github/workflows/tests.yml
name: Tests

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0 # the whole history, so the commit the map was made at is there

      - uses: ruby/setup-ruby@v1
        with:
          bundler-cache: true

      - name: Install Pitstop
        run: |
          git clone https://github.com/liiran/pitstop "$RUNNER_TEMP/pitstop"
          cd "$RUNNER_TEMP/pitstop"
          gem build pitstop.gemspec
          gem install ./pitstop-*.gem

      # On main: every test runs, and the map is kept for pull requests.
      - name: Run every test and record the map
        if: github.event_name == 'push'
        run: pitstop record

      - name: Keep the map
        if: github.event_name == 'push' && !cancelled() && hashFiles('.pitstop/map.json.gz') != ''
        uses: actions/cache/save@v6
        with:
          path: .pitstop/map.json.gz
          key: pitstop-map-${{ hashFiles('Gemfile.lock') }}-${{ github.sha }}

      # On a pull request: the tests the change can affect, or all of them without a map.
      - name: Fetch main's map
        if: github.event_name == 'pull_request'
        uses: actions/cache/restore@v6
        with:
          path: .pitstop/map.json.gz
          key: pitstop-map-${{ hashFiles('Gemfile.lock') }}-${{ github.event.pull_request.base.sha }}
          restore-keys: pitstop-map-${{ hashFiles('Gemfile.lock') }}-

      - name: Run the tests this change can affect
        if: github.event_name == 'pull_request'
        run: pitstop run --all-without-map
```

What the workflow relies on:

- **Only main saves a map, and pull requests only read one.** The map decides which tests get
  skipped, so it should never come from the change being tested.
- **The map is kept even when main's tests fail.** Tests that failed are marked in it and always
  run, so it is still a correct map.
- **Pitstop is cloned outside your project's folder** (`$RUNNER_TEMP`). A clone inside it would
  be new files in your project, and new Ruby files run everything. To stay on a version you
  have read, add `git checkout <commit>` after the `cd`.
- **Gems installed inside the project are fine.** `bundler-cache: true` puts them in
  `vendor/bundle` at the top of the project, which git doesn't track. Pitstop leaves untracked
  files there (and in `.bundle/`) out, the same as gems installed anywhere else on the machine.
- **The lockfile is part of the cache key,** so a map is only used with the gems it was recorded
  with. This matters most for a project that doesn't commit `Gemfile.lock` (most gems): nothing
  in git tells Pitstop that a library was updated there.
- **Your tests' own setup still applies.** Add the steps they need (a database, system
  packages), and name the command if it isn't the default: `pitstop record -- bin/rails test`.
  `ruby/setup-ruby` takes the Ruby version from your `.ruby-version` file; without one, give
  it a `ruby-version:` line.

| Exit status | Meaning |
|---|---|
| 0 | the selected tests passed (or nothing needed running) |
| 1 | tests failed, or the map couldn't be used; from `pitstop status`, there is no map to use |
| 3 | some selected tests didn't run, so the change isn't covered |
| 64 | wrong usage: no map yet (and no `--all-without-map`), an unknown option, a bad `.pitstop.yml` |

## What it picks

| You changed | Pitstop runs |
|---|---|
| The inside of a method or block (`def total … end`, a `scope` or callback block) | the tests that ran its old lines |
| A method that runs while the app boots | everything (said why) |
| Code that runs when a file loads (see below) | everything (said why) |
| A template Ruby's coverage saw (ERB) | every test that rendered it |
| A new template | everything (said why) |
| A test file (changed or new) | that whole file, if the test command runs it (see below) |
| `Gemfile.lock`, `config/**`, `db/schema.rb`, migrations, test helpers and support files | everything (said why) |
| Any other file (JSON, YAML, fixtures…) | everything (said why), also when a test was seen reading it |
| Docs, CI settings, CSS, JavaScript, images | nothing, unless a recorded test read the file or looked for it |
| A doc, script or browser file that a test read, or whose folder a test listed (see below) | the tests that read it or listed it |
| Only comments or blank lines | nothing |

Very small tests share their lines with the rest of their test file. Reading what a test ran
takes a moment, and where that costs more than half of the tests' own time (thousands of tests
of a millisecond or two each), the tests of a test file are read together after its first
three. A change that one of them ran then picks all of them.

Tests that failed or were skipped when the map was made always run: their lines weren't all
recorded, and a test that skips itself while being recorded (because coverage is on, say) may
not skip in an ordinary run. If the map's commit isn't in your repo, everything runs.

Installed gems are not followed, wherever they are. That includes gems Bundler installed inside
the project (`vendor/bundle` at its top, and Bundler's settings in `.bundle/`) when git doesn't
track them. `Gemfile.lock` says which gems those are, and a change to it runs everything.

### Code that runs when a file loads

A method's lines run when a test calls it, so the map knows which tests those are. Other code
runs once, when its file loads, which is before the first test. No test is linked to it, and a
test can still depend on it:

```ruby
# lib/limits.rb                      # lib/cart.rb
module Limits                        def full?
  MAX = 3                              @items.size >= Limits::MAX
end                                  end
```

A test of `Cart#full?` never runs a line of `lib/limits.rb`, and breaks when `MAX` changes.
So these changes run everything:

- **anything outside a method:** a constant, `validates`, `has_many`, `include`, `private`
- **a method added under a name that was already a method somewhere** (`def to_s`,
  `def initialize`, `def to_param` in a model): it may be replacing the one tests relied on
- **a method that is one line or empty** (`def max = 3`, a Rails action that only renders): its
  line runs on loading, and a call to it leaves nothing the map could tell apart
- **a Ruby file added, deleted or renamed**

Two exceptions, where Pitstop can be sure:

- **A file nothing loaded while the map was recorded** can't be changing what those tests do.
  It picks nothing.
- **A method added under a name nothing used before**, which is what most added methods are: a
  helper written for the change at hand. The recording keeps the name of every method any class
  had (the project's, its gems', Ruby's). When the new name is not among them, appears nowhere
  in the project's files, and belongs to a class whose methods no code lists and which doesn't
  ask Ruby to tell it of new methods (`method_added`, as a command-line library does to make
  every method a command), nothing could have been calling it or counting it. Pitstop picks
  the tests that ran the file, and the changed code that calls
  the new method is picked for its own change. The one thing this takes on trust: no code was
  already reaching for that name by building it (`public_send("on_#{kind}")`).

### Files a test reads

A test can also depend on a file without running a line of it, by reading it:

```ruby
# spec/changelog_spec.rb
Dir["changelog/*.md"].each do |path|                 # one example per changelog entry
  it "#{path} starts with a star" do
    expect(File.read(path)).to start_with("* ")
  end
end
```

"Docs run nothing" would skip this spec when an entry is edited, and when one is added. So
while it records, Pitstop also notes which of the project's files Ruby code opens, which
folders it lists (and with what pattern), and which files it checks for:

| What happened | Pitstop runs |
|---|---|
| A file that a test read was changed | the tests that read it |
| A file was added, deleted or renamed, and a test had listed its folder (`Dir["changelog/*.md"]`) or checked for it (`File.exist?`) | the tests that did |
| The reading or listing was done by a test file's own code as it loaded (the `Dir[...]` above) | that whole test file, so an example gets made for the new entry |
| It was done while the app was starting | everything (said why) |

- **A spec that reads your source files as text** runs when one of them changes, even if only
  a comment did.
- **This only ever adds tests.** A file no test read is treated as the table at the top says.
- **Other data files still run everything.** A JSON or YAML file that isn't docs runs everything
  when it changes, whether or not a test was seen reading it: such a file may be used in ways
  no read shows.
- **Your own `ignore` line wins.** If `.pitstop.yml` ignores a file that tests read, they are
  left out, and the output says so.

**What this leaves out, and the setting for it.** A test can use what an earlier test read,
without opening the file itself:

```ruby
def notes = $notes ||= File.read("docs/notes.md")   # read once, then kept in memory

def test_b = assert_includes(notes, "Setup")        # opens the file: linked to it
def test_c = assert_includes(notes, "Usage")        # gets the kept text: not linked
```

Change `docs/notes.md` and Pitstop picks `test_b`. It doesn't pick `test_c`, which nothing in
the recording ties to the file, though the change can break it. That failure shows up the next
time everything runs (recording the map is such a run), so it is found late, not never.

`tests_after_readers: true` in `.pitstop.yml` closes this. Then every test that ran after a
reader in the same process runs too, since any of them may be using what it read:

| | `docs/notes.md` changes | The price |
|---|---|---|
| Default | runs `test_b` | `test_c` is left out |
| `tests_after_readers: true` | runs `test_b`, `test_c` and every other test that ran after `test_b` | most of those tests have nothing to do with the file; for a file read early in a run, it is most of the suite |

Measured: every RuboCop commit adds a changelog entry, which one of its specs reads. Over its
last 8 commits `pitstop run` saved 26% of the test time by default and 15% with the setting,
which ran about 24,500 and 26,900 of its 36,500 tests at two commits where the default ran 650
and 1,700. When
files that tests read were changed on purpose in RuboCop and Fizzy (52 changes, 14 failing
tests), the default left none of the failing tests out. No test like `test_c` turned up in
either project, which says the case is uncommon there, not that it can't happen
([the numbers](bench/RESULTS.md#files-that-tests-read)).

The setting never applies to a file whose lines the map follows (Ruby, templates): the tests
that ran those lines are linked to them already.

**The same thing can happen with code, and no setting covers it.** A method that works
something out once and keeps it runs the working-out in whichever test asks first:

```ruby
def self.rates = @rates ||= build_rates   # worked out once, then kept

def test_a = assert_equal(1, Shop.rates["a"])   # asks first: runs build_rates, linked to it
def test_b = assert_equal(2, Shop.rates["b"])   # gets the kept table: not linked to build_rates
```

Change `build_rates` and Pitstop picks `test_a`, not `test_b`. Like the case above, the next
run of everything finds it. Tests that share a kept value this way depend on which of them runs
first, and this is a known limit of picking tests by the lines they ran. Code that is run
once *for* a group of tests by the test framework is different, and is followed: a
`before(:all)` or `before(:suite)` hook, or what a Rails parallel worker runs as it starts,
is linked to every test it was run for.

One more of this kind: a test that expects a call to be refused before it starts
(`assert_raises(ArgumentError) { Price.format }`, with an argument missing) never runs a line
of the method, so a change to the method's parameters doesn't pick it.

What Pitstop can't see with either setting, and you list under `global` in `.pitstop.yml`:

- **A file opened by a program that isn't Ruby,** such as a test that runs `git ls-files` or
  `cat`, or by a gem's own C code. A Ruby program that a test starts is followed.
- **A file read by a process that never runs a test,** such as the `rake` that starts the tests.
- **A test file that reads something as it loads, for the use of other test files.** That
  reading is taken to matter to the test file that did it.

One more kind of test needs care:

- **Tests that drive a browser** (Rails system tests). They depend on CSS and JavaScript, which
  Pitstop doesn't follow. Run them whole, as their own command. `bin/rails test` leaves
  `test/system` out, and so does Pitstop: a changed file in there is named in the output as left
  out, and not run.

## Checks it makes

`pitstop record` warns when the map would miss tests: when the framework ran more tests than
Pitstop recorded, or when project files loaded before coverage started. A change to one of those
files runs everything. (`bundle exec` loads a gem's gemspec, and the version file it requires,
first; anything more means something else loaded code early, such as another `RUBYOPT -r` or a
preloader.) It refuses to record tests running on several threads at once, because their lines
can't be told apart.

Some tests run other code as part of themselves, and Pitstop counts that code as part of the test:
- a Ruby process the test starts (a CLI test, say)
- a test the test builds and runs inside itself (a test of a test helper)
- a whole test suite the test runs in a subprocess

When recording, their lines belong to the outer test. When running, Pitstop doesn't filter them.

`pitstop run` checks that every selected test actually ran. A run that quietly ran fewer tests
than it selected would look like a perfect pass, so it fails instead (exit status 3), naming the
tests that didn't run.

## .pitstop.yml

Extra patterns for each list, added to the defaults, and the test command:

```yaml
command: bin/rails test
ignore: ["Gemfile.saas*"]      # changes here never need tests
global: ["app/lib/money.rb"]   # changes here run everything
```

The lists are `ignore`, `global`, `browser`, `tests`, `test_support` and `ruby`. A change to
`.pitstop.yml` itself always runs everything, whatever its `ignore` list says.
`tests_after_readers: true` is the one other setting (see
[Files a test reads](#files-a-test-reads)).

Your own patterns are checked before the built-in ones, so they can overrule them either way.
`ignore: ["Gemfile.saas*"]` stops a lockfile your tests never use from running everything.
`global: ["changelog/**"]` makes a change to a docs folder run everything, for a project where
something Pitstop can't see reads it. Where two of your own lists match the same file, `global`
wins.

`command` is a list of words (`bin/rails test` is two), started directly: nothing in it is read
by a shell, so `&&`, `>` and `$VAR` mean nothing there. For those, point it at a script.

## A project inside a bigger repository

Run Pitstop from the project's own folder (the one with its `Gemfile` and tests), say `backend/`
in a repository that also holds `frontend/`. Files elsewhere in the repository show up with `../`:

```
$ cd backend && pitstop list
  ../frontend/src/app.js   browser-only file                                          → 0 tests
  ../common/lib/money.rb   outside this project's folder, where the map can't follow it  → all tests
```

Docs and browser files elsewhere pick nothing. Anything else there runs everything, because the
map only follows files inside the project's folder. If a folder beside yours can't affect your
tests, say so:

```yaml
ignore: ["../mobile/**"]
```

## SimpleCov

Ruby has one coverage counter, and Pitstop and SimpleCov both read it.

- **`pitstop record`** switches SimpleCov off for that run and says so. (SimpleCov would report
  nothing covered, fail a `minimum_coverage` setting and overwrite your last real report.)
- **`pitstop run`** leaves SimpleCov alone, but a run of 40 tests out of 2,000 covers far less
  code than the whole suite. If you enforce a minimum, skip it for partial runs. Pitstop sets
  `PITSTOP` to `record` or `run` in the test process:

```ruby
SimpleCov.start do
  minimum_coverage 90 unless ENV["PITSTOP"] == "run"
end
```

## Safety

What Pitstop does on your machine, so you can decide where to use it:

- **It runs your test command, and nothing else.** No network access, no telemetry, nothing sent
  anywhere.
- **It writes only inside `.pitstop/`** in your project: the map, and working files it removes
  when a run ends. `.pitstop/` keeps itself out of git.
- **The map holds** these, and nothing else:
  - test names, file paths inside the project, line numbers, a commit id and the order the
    tests ran in;
  - the names of project files your tests read or looked for, and the patterns they listed
    folders with. Names only: `.env` can appear in a map if a test read it, what it says
    can't. In a Rails app these include the paths its tests requested, because Rails looks
    for each one under `public/`;
  - the names of methods (your code's, your gems' and Ruby's) and of your project's classes.

  It holds no source code, no file contents, no environment variables and no paths from
  outside the project.
- **The map and `.pitstop.yml` are read as plain data** and checked before use. A map that isn't
  one Pitstop wrote is refused.
- **`pitstop list` and `pitstop status` run no project code.** They read the map and ask git
  what changed.
- **The map decides which tests get skipped**, so use one made by a build you trust (your main
  branch's CI), not one that arrives with the change being tested.

`pitstop record` and `pitstop run` load a small file into the test process through `RUBYOPT`, and
every Ruby process your tests start inherits it. In a process run by an older Ruby, or by JRuby,
it does nothing.

While recording (not during `pitstop run`), that file also puts small methods of its own in
front of Ruby's file methods (`File.read`, `File.exist?`, `Dir.glob` and the like) and its
method listings (`instance_methods`, `methods`), to note what your tests read. They hand every
call on unchanged and give back what Ruby gives back. What a test could still notice:

- those methods report a different `arity`, and `File`, `IO`, `Dir`, `FileTest`, `Module` and
  `Kernel` (so every object) gain private methods named `__pitstop_…`;
- on Ruby before 3.4, an error raised by one of them (`File.read` of a missing file) has one
  extra line at the top of its trace;
- code that runs in another Ractor works as usual, but what it reads isn't noted.

To report a security problem, see [SECURITY.md](SECURITY.md).

## Developing

```sh
ruby -Ilib -Itest -e 'Dir["test/unit/*_test.rb"].each { require "./#{_1}" }'
```

The tests build small throwaway projects in real git repos and run the real `pitstop` on them.
For the framework matrix, install the extra gems outside your system gems:

```sh
gem install --install-dir tmp/gems minitest:6.1.0 minitest:5.27.0 rspec activesupport simplecov minitest-reporters
```

Anything that forks (Rails' parallel workers, a test that forks) is tested on Linux; on Windows
those tests skip. `compose.yaml` has a Linux environment.

Five environment variables exist for working on Pitstop itself, and none is needed to use it:
`PITSTOP_KEEP_RUNS=1` keeps the working files of a recording in `.pitstop/runs/`,
`PITSTOP_GRANULARITY=test` or `file` fixes how often coverage is read while recording
(`PITSTOP_READ_FLOOR_MS` is how slow a read must be before a file's tests are read together),
`PITSTOP_COVER_LIBRARIES=1` makes a recording count lines in gems and test files too (it
doesn't by default, which is most of why recording is cheap), and
`PITSTOP_EAGER_LOAD=0` stops a recording from loading a Rails app's code up front.

`bench/` holds the scripts that run Pitstop on real apps (one change at a time, their real
commits replayed, planted bugs), the numbers they produced (`bench/results/`) and the page
written from them, [bench/RESULTS.md](bench/RESULTS.md).
