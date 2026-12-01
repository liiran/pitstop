# Safety, in full

The [README](../README.md#safety) has the short version.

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

To report a security problem, see [SECURITY.md](../SECURITY.md).

