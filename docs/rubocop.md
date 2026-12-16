# RuboCop setup and cleanup

## Current configuration

`.rubocop.yml` defines the rules and inherits `.rubocop_todo.yml`. The todo file excludes specific files from individual rules. The two files' exclusion lists are merged. A clean run means RuboCop found no offenses outside the configured exclusions.

GitHub Actions runs `bundle exec rubocop` as a separate job on pull requests against `master`.

## Run RuboCop locally

Run the full check or select a single rule:

```bash
bundle exec rubocop
bundle exec rubocop --only RSpec/DescribedClass
```

## Remove exclusions

1. Pick one rule or a small group of related files.
2. Remove the matching exclusions from `.rubocop_todo.yml`. If this leaves a rule with no exclusions in the todo file, remove its entry.
3. Fix the offenses. RuboCop cannot correct offenses while the exclusions hide them. Prefer safe autocorrect (`-a`). If you use unsafe autocorrect (`-A`), review each change.
4. Run `bundle exec rubocop` again. Review the diff for unrelated fixes or new exclusions.

If you regenerate the todo file, use:

```bash
bundle exec rubocop --auto-gen-config --auto-gen-only-exclude --no-exclude-limit
```

These options record exclusions by file instead of relaxing limits or disabling rules. Review the generated diff. Keep only the changes for the offenses you fixed.

If the todo file becomes empty, delete it. Remove `inherit_from: .rubocop_todo.yml` from `.rubocop.yml`.

## Pre-commit hook (optional)

Overcommit is in the development group of the Gemfile. Its pre-commit hook runs RuboCop on staged files. To install it:

```bash
bundle exec overcommit --install
```

If you install the hook, fix any failures before you commit. To remove the hook if you no longer want to use Overcommit:

```bash
bundle exec overcommit --uninstall
```
