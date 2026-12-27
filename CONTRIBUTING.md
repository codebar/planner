# Contributing to codebar's planner

1. [Fork the repo](https://help.github.com/articles/fork-a-repo/).
2. Clone your repo.

    ```
    git clone git@github.com:USERNAME/planner.git
    cd planner
    ```

3. Setup & start the application. See the [Quick start](https://github.com/codebar/planner#quick-start) section of the README for full setup instructions (mise, PostgreSQL, ImageMagick). Once set up:

    ```
    bundle exec rails server
    ```

4. Have a look around to get a feel for the app.
5. Run `bundle exec rspec` before you make changes.

## What we expect from a pull request

Required:

- Add a test for any change in behavior.
- Make sure that `bundle exec rspec` and `bundle exec rubocop` pass.
- Say what you tested and what you could not test in the pull request description.

Before you submit:

- For larger changes, open an issue first so we can agree on the approach. At roughly 400 changed lines, propose a stack of smaller pull requests.
- Keep each pull request to one concern. Put unrelated refactors and reformatting in separate pull requests.
- Start the description with what changed and why. Put the details below.
- Follow the conventions in the code you change.
- If you use a coding agent, read the [AI policy](AI-POLICY.md).

## Commits and history

We merge pull requests with a merge commit. The commits on your branch become part of the history of `master`.

- Keep each commit focused on one logical change. Put a behavior change and its test in the same commit.
- Make sure that the tests pass at each commit. If you install the [optional Overcommit hook](docs/rubocop.md#pre-commit-hook-optional), make sure that it passes too. Do not bypass it.
- Rebase your branch on `master` instead of merging `master` into it. Keep merge commits off your branch.
- While your changes are local, mark corrections with `git commit --fixup <sha>`. Before you share or push your work, fold them into the original commits with `git rebase -i --autosquash master`. After review starts, add corrections in separate commits. Do not rewrite reviewed history without agreement.
- Describe the change in each commit subject. A prefix such as `fix:` or `test:` is optional. Remove temporary subjects such as `wip`, `fixup!`, `temp`, `oops`, and `fix typo`.

Push to your fork and [open a pull request on GitHub](https://help.github.com/articles/creating-a-pull-request/) against the upstream repository.

Syntax guidelines:

* No trailing whitespace. Blank lines should not have any space.
* `my_method(my_arg)` or `my_method` and _not_ `my_method( my_arg )`
* `a = b` and not `a=b`.
* Aim for 1.9 hash syntax - `{ dog: "Akira", cat: "Rocky" }` rather than `{ :dog => "Akira", :pug => "Rocky" }`
* Follow the conventions you see used in the source already.

## Deploys and preboot

Production runs with [Heroku preboot](https://devcenter.heroku.com/articles/preboot). New web dynos start before the old ones stop, which avoids the brief 503 window of a normal restart deploy, provided the new dynos boot successfully. Traffic switches to the new dynos about 3 minutes after the deploy completes (whether or not they boot cleanly), and the old dynos shut down then.

What this means when you deploy:

* New code starts serving about 3 minutes after the deploy. Wait for the switchover before you verify a fix on production.
* During the overlap two code versions run side by side, but only one serves traffic. `heroku ps` shows only the new dynos; the still-serving old dynos do not appear in it. Watch `heroku logs --tail` to see the old dynos shut down after the switch.
* To stop a bad dyno immediately, use `heroku ps:stop`. With preboot, a plain `heroku restart` only fully takes effect after restarts have stopped for about 3 minutes.
* A migration that cannot run against the old code needs preboot temporarily disabled: `heroku features:disable preboot`, deploy, then `heroku features:enable preboot`. See the migration guidance in `AGENTS.md`.

Only the `web` process type is affected. One-off dynos and scheduled jobs behave as before.
