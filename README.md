# zsh-calcium

A zsh plugin that lets you type `= 2 * (3 + 4)` at the prompt and get an answer, without quoting the expression yourself. The calculation is done by an external program, either `qalc` or `numbat`. The plugin only handles the shell side: quoting, remembering the previous result and substituting the previous result if you want to reuse it.

```
$ = 2 * (3 + 4)
2 × (3 + 4) = 14
$ = 5 tons * 10m/s^2
(5 tonnes) × (10 meters/(second²)) = 50 kN
$ = _ * 120ft -> kWh
(50 kilonewtons) × (120 feet) = 0.508 kW·h
```

(Output shown is illustrative. What you see depends on the calculator you use and its config.)


## The problem it solves

Zsh treats characters like `*`, `(`, `)`, `^` and `<` as syntax, so `calc 2 * (3 + 4)` fails before the calculator ever runs. The usual fix is to wrap the expression in quotes every time. This plugin rebinds the Enter key so that a line starting with `=` followed by whitespace gets quoted automatically just before zsh parses it.


## Requirements

- One of the supported calculators, available in `PATH`:
  - [Qalculate!](https://qalculate.github.io/) (the `qalc` command). This is the default. It accepts loosely formatted input and has good unit support. It may already be preinstalled on your system.
  - [Numbat](https://numbat.dev/). Stricter, statically typed, also has units.

Which one of these two calculators you use ist mostly a matter of taste.

The plugin has not been checked against a specific minimum zsh version. If something breaks on an older release, please open an issue with the version you use.


## Installation

### Manual Installation

The plugin only needs the file `zsh-calcium.zsh`. Clone the repos or save just this file somewhere on disk and source it from your `.zshrc`, after setting any configuration variables:

```zsh
CALCIUM_CALCULATOR=qalc
source /path/to/zsh-calcium/zsh-calcium.zsh
```
Replace the path with wherever you saved the file.

### Installation with a plugin manager

I generally do not recommend using a plugin manager and in my opinion, the manual installation is both easier and better.
However, if you do want to use one, this should work in the normal way you would install any other plugin with your plugin manager.


## Usage

Start the line with `=`, then at least one space, then the expression. The space is required. Leading whitespace before the `=` is allowed.

```
= 2 * (3 + 4)
= 5 tons * 10m/s^2
= sqrt(2) ^ 10
```

Press Enter. The plugin quotes the expression, replaces the line you typed with the quoted version for execution, and the calculator prints the result.


### Reusing the previous result

A standalone `_` stands for the result of the previous successful calculation in the current shell:

```
= 5 tons * 10m/s^2
= _ * 120ft -> kWh
```

A `_` is only replaced when it is not next to a letter, digit or another underscore. Identifiers such as `speed_of_light` and number literals such as `1_000` are left alone.
The stored result is a shell variable local to that zsh process. A new terminal starts without one.


## Configuration

Set these in `.zshrc` before sourcing the plugin.
If a config parameter is not set, the default is used.

### CALCIUM_CALCULATOR

Default: `qalc`. Allowed values: `qalc`, `numbat`.

### CALCIUM_HIST_IGNORE_SPACE_MODE

Default: `session`. Allowed values: `session`, `discard`.

This only matters if the zsh option `hist_ignore_space` is set. In that case a calculation typed with a leading space (for example ` = 1+1`) is meant to be private, and there are two ways to honour that:

`session` keeps the line in the history of the current shell but never writes it to the history file. It does this by adding the pattern ` *` to `HISTORY_IGNORE`, once. You can still press the up arrow to recall and fix the line. The downsides: it changes the global `HISTORY_IGNORE`, and the change stays after you unset `hist_ignore_space` (meaning it affects every line starting with a space, not only calculations). The line as you typed it remains visible in `history` and `fc -l` until the shell exits.

`discard` never adds the line to the history at all, in memory or on disk. It touches no global state and gives the strongest privacy. The downside is that the up arrow brings back the previous quoted command rather than the line you typed, which gets annoying quickly.


## Syntax highlighting

There is optional support for [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting). It colours calculator lines so they look different from normal commands. It is not enabled automatically. Add `calcium` to the highlighter list in `.zshrc`, after `main`, e.g.:

```zsh
typeset -ga ZSH_HIGHLIGHT_HIGHLIGHTERS=(main calcium brackets)
```

`calcium` has to come after `main`, otherwise `main` paints over it. A line is highlighted when it has the same shape the Enter key treats as a calculation: optional whitespace, `=`, at least one whitespace character, then anything.

Two styles are used, with these defaults, applied only if you have not set them yourself:

| Style         | Applies to     | Default           |
|---------------|----------------|-------------------|
| `calcium_eq`  | the `=`        | `fg=magenta,bold` |
| `calcium_arg` | the expression | `fg=magenta`      |

To change them:

```zsh
typeset -A ZSH_HIGHLIGHT_STYLES
ZSH_HIGHLIGHT_STYLES[calcium_eq]='fg=cyan,bold'
ZSH_HIGHLIGHT_STYLES[calcium_arg]='fg=cyan'
```

fast-syntax-highlighting is not (yet?) supported.


## License
This software is distributed under the GNU General Public License v3.0.
Written by Samsu-F, 2026.
github.com/Samsu-F
