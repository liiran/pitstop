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
  map has no entry for, such as tests a commit had just added. Those can't be looked for by
  name. For 38 of them the count was compared: `pitstop run` failed as many tests as the
  whole suite. For the other 3, Pitstop ran everything.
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
  other jobs, as a cache or an artifact. Done at every merge, this is what keeps the map fresh.
- **On a pull request:** fetch main's map into `.pitstop/`, then `pitstop run --all-without-map`.
  With a map it runs the tests the change can affect. With none it can use (the first run, a
  cache that expired) it runs every test and says why.

The pull request's checkout needs the commit the map was made at (a full clone, not a shallow
one).

A GitHub Actions workflow to copy, what it relies on, and the exit statuses:
[docs/ci.md](docs/ci.md).

## What it picks

| You changed | Pitstop runs |
|---|---|
| The inside of a method or block (`def total … end`, a `scope` or callback block) | the tests that ran its old lines |
| A method that runs while the app boots | everything (said why) |
| Code that runs when a file loads (see below) | everything (said why) |
| A template Ruby's coverage saw (ERB) | every test that rendered it |
| A new template | everything (said why) |
| A test file (changed or new) | that whole file, if the test command runs it |
| `Gemfile.lock`, `config/**`, `db/schema.rb`, migrations, test helpers and support files | everything (said why) |
| Any other file (JSON, YAML, fixtures…) | everything (said why), also when a test was seen reading it |
| Docs, CI settings, CSS, JavaScript, images | nothing, unless a recorded test read the file or looked for it |
| A doc, script or browser file that a test read, or whose folder a test listed (see below) | the tests that read it or listed it |
| Only comments or blank lines | nothing |

Tests that failed or were skipped when the map was made always run, because their lines weren't
all recorded.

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
  `def initialize`): it may be replacing the one tests relied on
- **a method that is one line or empty** (`def max = 3`): its line runs on loading
- **a Ruby file added, deleted or renamed**

Two exceptions, where Pitstop can be sure:

- **A file nothing loaded while the map was recorded** picks nothing.
- **A method added under a name nothing used before,** which is what most added methods are: a
  helper written for the change at hand. Pitstop picks the tests that ran the file
  ([when a name counts as unused](docs/what-it-picks.md#code-that-runs-when-a-file-loads)).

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
folders it lists, and which files it checks for:

- **A file that a test read was changed:** the tests that read it run.
- **A file was added or deleted in a folder a test had listed:** the tests that listed it run.
- **This only ever adds tests.** A data file that isn't docs (JSON, YAML) still runs everything.

### What it can still miss

A test that depends on a change without running or reading it. The known cases:

- **A value read or worked out once, then kept in memory.**

  ```ruby
  def notes = $notes ||= File.read("docs/notes.md")   # read once, then kept

  def test_b = assert_includes(notes, "Setup")        # opens the file: linked to it
  def test_c = assert_includes(notes, "Usage")        # gets the kept text: not linked
  ```

  Change `docs/notes.md` and Pitstop picks `test_b`, not `test_c`. The same goes for a method
  that works a value out once (`@rates ||= build_rates`). The failure shows up the next time
  everything runs, and recording the map is such a run, so it is found late, not never.
  For files, `tests_after_readers: true` in `.pitstop.yml` closes this by also running every
  test that ran after a reader. It costs speed: over RuboCop's last 8 commits the saving fell
  from 26% to 15%. No setting covers the code case.
- **A test that expects a call to be refused before it starts**
  (`assert_raises(ArgumentError) { Price.format }`) never runs a line of the method, so a change
  to the method's parameters doesn't pick it.
- **A file opened by a program that isn't Ruby,** such as a test that runs `git ls-files`. List
  such files under `global` in `.pitstop.yml`.
- **Tests that drive a browser** (Rails system tests) depend on CSS and JavaScript, which
  Pitstop doesn't follow. Run them whole, as their own command.

Every rule and exception, with the examples: [docs/what-it-picks.md](docs/what-it-picks.md).

## Checks it makes

- **`pitstop record` warns when the map would miss tests:** when the framework ran more tests
  than Pitstop recorded, or when project files loaded before coverage started. It refuses to
  record tests running on several threads at once, because their lines can't be told apart.
- **`pitstop run` checks that every selected test actually ran.** A run that quietly ran fewer
  tests than it selected would look like a perfect pass, so it fails instead (exit status 3),
  naming the tests that didn't run.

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
[What it can still miss](#what-it-can-still-miss)).

Your own patterns are checked before the built-in ones, so they can overrule them either way.
`ignore: ["Gemfile.saas*"]` stops a lockfile your tests never use from running everything.
`global: ["changelog/**"]` makes a change to a docs folder run everything, for a project where
something Pitstop can't see reads it. Where two of your own lists match the same file, `global`
wins.

`command` is a list of words (`bin/rails test` is two), started directly: nothing in it is read
by a shell, so `&&`, `>` and `$VAR` mean nothing there. For those, point it at a script.

In a repository that holds several projects, run Pitstop from the project's own folder (the one
with its `Gemfile` and tests). A change elsewhere in the repository runs everything unless it
is docs or browser files, or you ignore the folder: `ignore: ["../mobile/**"]`
([more](docs/what-it-picks.md#a-project-inside-a-bigger-repository)).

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

- **It runs your test command, and nothing else.** No network access, no telemetry, nothing sent
  anywhere.
- **It writes only inside `.pitstop/`** in your project, which keeps itself out of git.
- **The map holds names, not contents:** test names, file paths inside the project, line
  numbers, method and class names, and the names of files your tests read. No source code, no
  file contents, no environment variables.
- **`pitstop list` and `pitstop status` run no project code.** They read the map and ask git
  what changed.
- **The map decides which tests get skipped**, so use one made by a build you trust (your main
  branch's CI), not one that arrives with the change being tested.
- **While recording, it watches what your tests read.** It puts small methods of its own in
  front of Ruby's file methods (`File.read`, `Dir.glob` and the like). They hand every call on
  unchanged.

Everything the map holds and everything a test could notice: [docs/safety.md](docs/safety.md).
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
