# Plants a small bug inside a method that a real commit added, and checks that every test the
# bug breaks is among the tests Pitstop picked for that commit.
#
#   ruby bench/e2e/added.rb <app dir> <results.jsonl> <commit>[,<commit>...]
#
# A method added under a name nothing used before is the one kind of code that runs when a file
# loads which Pitstop narrows: it picks the tests that ran the file, where every other such
# change runs everything. This is the check on that rule. For each commit:
#
#   1. the map is the one kept for the commit before it (MAPS), as in the replay
#   2. at the commit, Pitstop is asked what it picks; each method it says was "added under a name
#      nothing used before" gets one small bug (see sites.rb), in turn
#   3. with the bug in, `pitstop run` runs, then the whole suite. Every test the whole suite
#      fails that the map knows has to be among the picked ones. (A test the commit itself
#      added is in a changed test file, which runs whole.)
#
# One JSON line per planted bug is added to the results file; bugs already there are skipped.
#
# Environment:
#   PLAIN_COMMAND  the whole suite without Pitstop (required)
#   MAPS           the folder of kept maps, one per commit, named by commit id (required)
#   SETUP          a shell line run after the checkout (install gems, prepare the database)
#   SEED           picks the place in each method (default 1)
require "fileutils"
require_relative "bench"
require_relative "sites"
require File.join(Bench::PITSTOP_DIR, "lib", "pitstop", "units")

app, out_path, commits, *rest = ARGV
command = rest.first == "--" ? rest.drop(1) : []
tail = command.empty? ? [] : ["--", *command]
plain = ENV.fetch("PLAIN_COMMAND").split
maps = ENV.fetch("MAPS")
setup = ENV["SETUP"]
random = Random.new(Integer(ENV.fetch("SEED", "1")))
Dir.chdir(app)
start = Bench.git("rev-parse", "HEAD")
earlier = File.exist?(out_path) ? File.readlines(out_path).map { JSON.parse(_1) } : []
done = earlier.map { _1.values_at("sha", "path", "method") }
save = ->(row) { File.write(out_path, JSON.generate(row) + "\n", mode: "a") }

begin
  commits.split(",").each do |commit|
    sha = Bench.git("rev-parse", commit)
    parent = Bench.git("rev-parse", "#{sha}^")
    map_path = Dir[File.join(maps, "#{parent}*.json.gz")].first
    next puts("#{sha[0, 9]}: no kept map for the commit before it (#{parent[0, 9]})") unless map_path

    system("git", "checkout", "-q", "-f", "--detach", sha) or abort "couldn't check out #{sha[0, 9]}"
    system("git", "clean", "-fdq")
    abort "setup failed at #{sha[0, 9]}" if setup && !system("sh", "-c", setup)
    FileUtils.mkdir_p(".pitstop")
    File.write(".pitstop/.gitignore", "*\n")
    FileUtils.cp(map_path, ".pitstop/map.json.gz")
    map = Bench.map
    baseline = map["tests"].count { _1[3] == "fail" }
    known = map["tests"].map(&:first).to_set
    failed = ->(output, code) { code != 0 && (baseline.zero? || output.scan(/(\d+) (?:failures|errors)/).flatten.sum(&:to_i) > baseline || Bench.framework_ran(output).zero?) }
    # The tests a run's output says failed that the map knows (how they are read: Bench.failures).
    failing = ->(output) { Bench.failures(output, map["tests"]).select { known.include?(_1) } }

    listed, = Bench.sh(*Bench::PITSTOP, "list", "--json")
    json = Bench.selection(listed)
    if json["run_all"]
      puts "#{sha[0, 9]}: runs everything (#{json['run_all'][0, 100]}), nothing to check"
      next
    end
    added = json["reasons"].filter_map do |reason|
      key = reason["what"][/\A(.+) added under a name nothing used before/, 1]
      [reason["path"], key] if key
    end
    puts "#{sha[0, 9]}: #{added.size} added methods narrowed, #{Bench.selected_ids(json, map).size} of #{map['tests'].size} tests picked"

    added.each do |path, key|
      next if done.include?([sha, path, key])

      source = File.binread(path)
      unit = Pitstop::Units.parse(source.dup.force_encoding("UTF-8"))[key]
      parsed = Prism.parse(source)
      sites = unit && parsed.success? ? Sites.new.tap { parsed.value.accept(_1) }.found : []
      sites = sites.select { |offset, length, to,| offset >= unit.start_offset && offset + length <= unit.end_offset }
      sites = sites.select { |offset, length, to,| Prism.parse(source.dup.tap { _1[offset, length] = to }).success? }
      row = { sha: sha[0, 9], path:, method: key }
      if sites.empty?
        save.(row.merge(checked: false, why: "no place in it for one of the small bugs"))
        puts "  #{key}: no place in it for one of the small bugs"
        next
      end

      offset, length, to, line, _, what = sites.sample(random:)
      row.merge!(line:, what:)
      File.binwrite(path, source.dup.tap { _1[offset, length] = to })
      begin
        listed, = Bench.sh(*Bench::PITSTOP, "list", "--json")
        now = Bench.selection(listed)
        picked = now["run_all"] ? nil : Bench.selected_ids(now, map).to_set
        row[:picked] = picked ? picked.size : "all"
        out, code, row[:run_s] = Bench.sh(*Bench::PITSTOP, "run", *tail)
        row[:run_exit] = code
        caught = failed.(out, code)

        full, full_code, row[:plain_s] = Bench.sh(*plain)
        broken = failed.(full, full_code)
        left_out = picked ? failing.(full).reject { picked.include?(_1) } : []
        if broken && (!caught || left_out.any?)
          again, again_code, = Bench.sh(*plain) # once more, to rule out a test that fails now and then
          broken = failed.(again, again_code)
          left_out &= failing.(again)
        end
        row[:failing] = broken ? failing.(full).size : 0
        row[:read] = Bench.failures(full, map["tests"]).size
        row[:reported] = Bench.failures_reported(full)
        # The same count for `pitstop run`. A failing test the map has no entry for (one the commit
        # added) can't be looked for by name: equal counts show it ran and failed all the same.
        row[:run_reported] = Bench.failures_reported(out)
        row[:left_out_count] = broken ? left_out.size : 0
        row[:left_out] = broken ? left_out.first(20) : []
        row[:caught_by] = if !broken then failed.(full, full_code) ? "nothing (a flaky failure)" : "nothing"
                          elsif !caught then "whole suite only"
                          elsif left_out.any? then "selection, but not every failing test"
                          else "selection"
                          end
      ensure
        File.binwrite(path, source)
      end
      save.(row)
      puts "  #{path}:#{line} #{key} (#{what}): picked #{row[:picked]}, #{row[:failing]} failing, caught by #{row[:caught_by]}" \
           "#{" (#{row[:left_out_count]} left out, such as #{row[:left_out].first(3).join(', ')})" unless row[:left_out].empty?}"
    end
  end
ensure
  system("git", "checkout", "-q", "-f", "--detach", start)
end

rows = File.exist?(out_path) ? File.readlines(out_path).map { JSON.parse(_1) }.reject { _1["checked"] == false } : []
catchable = rows.reject { _1["caught_by"].start_with?("nothing") }
puts "\n#{rows.size} bugs planted in added methods: #{catchable.size} caught by the whole suite, " \
     "#{catchable.count { _1['caught_by'] == 'selection' }} of those by Pitstop's selection with every failing test picked, " \
     "#{rows.size - catchable.size} caught by no test. " \
     "#{catchable.sum { _1['failing'].to_i }} failing tests in all, #{catchable.sum { _1['left_out_count'].to_i }} of them left out."
