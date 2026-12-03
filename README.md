# rthbin

Small command-line tools I use every day, shared in case they are useful to
you too. Everything here is under the MIT license.

| Tool | What it does | Runs on |
|---|---|---|
| [`rst`](rst) | Repo status: reports, pulls, or pushes every git repo in a folder at once | macOS, Linux |
| [`o`](o) | Opens an app by a short alias: `o vsc .`, `o chrome example.com` | macOS |
| [`fh`](fh) | Opens a folder in Finder: `fh`, `fh ~/Downloads` | macOS |
| [`clean`](clean) | Stops background processes that slow a Mac down, and restarts Plex | macOS |
| [`mau-watcher/`](mau-watcher/) | Stops the Microsoft AutoUpdate popup from appearing | macOS |

## Install

Clone this repo and put it on your `PATH`:

```sh
git clone https://github.com/rtholmes/rthbin.git ~/rthbin
echo 'export PATH="$HOME/rthbin:$PATH"' >> ~/.zshrc
```

Then open a new terminal tab. The one exception is `mau-watcher`, which runs
in the background and so has its own installer; see
[its README](mau-watcher/README.md).

## rst

`rst` is short for repo status. Run it inside a git repo and it works on that
repo. Run it in a folder of repos, such as `~/dev`, and it works on every repo
directly inside it.

```
rst              status of each repo, from what git already knows
rst -f           fetch first, so the ahead and behind counts are current
rst pull         fast-forward each repo that has an upstream
rst push         push each repo with commits its upstream does not have
rst help         everything else
```

It needs git 2.11 or newer. Fetches, pulls, and pushes run a few at a time,
nothing ever prompts for a password, and a host that does not answer is
reported while the others carry on. The smoke test,
[`test/rst-test.sh`](test/rst-test.sh), builds throwaway repos
for every situation it reports and checks the output; run it after changing
the script.

## o

`o` opens an app by a short alias, or by its full name, and passes anything
else on to `open`:

```
o vsc .                       the current folder in Visual Studio Code
o chrome https://example.com  that page in Chrome
o Preview report.pdf          any app, by name
o -l                          list the aliases
```

Neither aliases nor app names are case sensitive, so `o preview` opens
Preview; aliases are only for shortening a name. `vsc` and `chrome` are built
in; add your own in `~/.zshrc` as `name=App` pairs separated by semicolons:

```sh
export O_ALIASES="ff=Firefox;slack=Slack;word=Microsoft Word"
```

[`test/o-test.sh`](test/o-test.sh) checks `o` and `fh` against a stand-in
for `open`, so running it opens nothing.

## fh

`fh` opens the current folder in Finder, and `fh <folder>` opens that one.

## clean

`clean` stops a handful of macOS background processes that are known for
slowing a Mac down: Microsoft AutoUpdate, Photos' `mediaanalysisd`, and two of
Spotlight's indexers, `corespotlightd` and `spotlightknowledged.updater`. Then
it restarts Plex Media Server, if that is installed. `clean -w` stops the
extensions that play video wallpapers as well. Nothing is deleted, and macOS
starts each process again when it next wants it, so this clears a slowdown
rather than preventing the next one. `clean -h` lists the processes and says
why each is there.

Plex is asked to quit, so that it can close its library properly, and is only
stopped by force if it is still running 10 seconds later.
[`test/clean-test.sh`](test/clean-test.sh) checks all of this against
stand-ins for the commands involved, so running it stops nothing.
