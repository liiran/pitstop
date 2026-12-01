# What Pitstop picks, in full

The [README](../README.md#what-it-picks) has the table and the cases most projects meet. This page has every rule, every exception and what Pitstop can't see.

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

## Code that runs when a file loads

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

## Files a test reads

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
([the numbers](../bench/RESULTS.md#files-that-tests-read)).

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

