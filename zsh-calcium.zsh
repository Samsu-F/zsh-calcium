# zsh-calcium is a simple calculator plugin. When using "=", quote the expression before executing it.
# Written by Samsu-F, 2026
# github.com/Samsu-F/zsh-calcium
#
# Usage:
#     = 2 * (3 + 4)
#     = 5 tons * 10m/s^2
#     = _ * 120ft -> kWh        # a standalone `_` stands for the previous result
#
# Requires an interactive zsh and one of the supported calculators (see CALCIUM_CALCULATOR).
#
#
# ######## CONFIG ########
#
# Set these variables in your .zshrc *before* sourcing the plugin.
#
#
# CALCIUM_CALCULATOR   (default: qalc)
#
#   The program that evaluates the expressions. Supported values:
#
#     qalc    The command line frontend of Qalculate! (https://qalculate.github.io/),
#             a powerful and versatile scientific calculator with great support for
#             physical units.
#             This is the default because it is widely packaged, so the plugin works
#             out of the box on most systems, and it accepts very forgiving input.
#             You may need to install it separately if you want to use it and it did
#             not come preinstalled on your system.
#
#     numbat  https://numbat.dev/, a statically typed language for scientific
#             computations with first-class support for physical units. It usually
#             has to be installed separately.
#
#   If the chosen program is not found in PATH, the plugin prints a warning and disables itself.
#
#
# CALCIUM_HIST_IGNORE_SPACE_MODE   (default: session)
#
#   Only relevant if the zsh option `hist_ignore_space` is set. In that case, a calculation
#   typed with a leading space (e.g. `␣= 1+1`) is treated as private. Without
#   `hist_ignore_space`, every calculation is saved to the history as you typed it, and this
#   variable has no effect. There are two ways to honour the leading space:
#
#     session  Keep the line in the in-memory history of the current shell, but never write
#              it to the history file. This is implemented by adding the pattern ` *` to
#              HISTORY_IGNORE (once), which zsh applies when history is written.
#              If you don't plan on unsetting `hist_ignore_space` after having run calcium
#              commands (or if you don't know what any of that means), this mode will give
#              you the better experience.
#              + You can still press the up arrow to recall, fix, or reuse the calculation.
#              - Modifies the global HISTORY_IGNORE. The change stays in effect even if you
#                later unset `hist_ignore_space`, and it applies to every line starting with
#                a space, not just calculations.
#              - The line stays visible in `history` / `fc -l` for the whole session.
#              - Relies on your zsh honouring HISTORY_IGNORE when writing the history file.
#
#     discard  Never add the line to the history at all, neither in memory nor on disk.
#              + Touches no global state, and leaves nothing behind in the shell.
#              + The strongest privacy guarantee.
#              - Pressing the up arrow will recall the quoted version of the last command,
#                which can be a bit annoying.
#
#
# CALCIUM_REQUIRE_SPACE   (default: 1)
#
#   Whether a space is required after the equal sign.
#
#     0   No space required after the equal sign. `=3+1` will work and has one less
#         less character you need to type. `=rm` will give you a rontometer in the
#         calcium calculator, not the path of the rm executable.
#
#     1   Require a space after the equal sign, meaning `= 3+1` and `= rm` will be
#         treated as calcium commands, but `=ls` and `=rm` will still work as normal
#         shell commands. See zsh documentation on this glob at
#         https://zsh.sourceforge.io/Doc/Release/Expansion.html#g_t_0060_003d_0027-expansion

: "${CALCIUM_CALCULATOR:=qalc}"
: "${CALCIUM_HIST_IGNORE_SPACE_MODE:=session}"
: "${CALCIUM_REQUIRE_SPACE:=1}"



# For documentation on the included zsh-syntax-highlighter, see the bottom of this file



# Temporarily change options. This cannot be put inside the big anonymous function, because we
# need these options set while the anonymous function is parsed, not just while it runs.
'builtin' 'local' '-a' 'calcium_sourcetime_zsh_options'
[[ -o 'unset'           ]] && calcium_sourcetime_zsh_options+=('unset')
[[ -o 'no_brace_expand' ]] && calcium_sourcetime_zsh_options+=('no_brace_expand')
[[ -o 'aliases'         ]] && calcium_sourcetime_zsh_options+=('aliases')
'builtin' 'setopt' 'no_aliases' 'no_unset' 'brace_expand'


() {
    emulate -L zsh
    setopt localoptions no_unset warncreateglobal extended_glob no_short_loops no_auto_pushd


    ######## verify some assertions ########
    # this only guarantees their validity for source time, not for the run time, as the parameters could be reassigned later.

    [[ -o interactive ]] || return 1    # sourcing this in a non-interactive shell would most likely break things
                                        # and would not make sense anyway.

    case "${CALCIUM_HIST_IGNORE_SPACE_MODE}" in
        session|discard) ;;
        *)
            printf "\033[1;33mzsh-calcium: Unexpected value for CALCIUM_HIST_IGNORE_SPACE_MODE. Expected 'session' or 'discard' but found '%s'. Aborting.\033[0m\n" "${CALCIUM_HIST_IGNORE_SPACE_MODE}" >&2
            return 1
            ;;
    esac

    case "${CALCIUM_REQUIRE_SPACE}" in
        0|1) ;;
        *)
            printf "\033[1;33mzsh-calcium: Unexpected value for CALCIUM_REQUIRE_SPACE. Expected '0' or '1' but found '%s'. Aborting.\033[0m\n" "${CALCIUM_REQUIRE_SPACE}" >&2
            return 1
            ;;
    esac

    case "${CALCIUM_CALCULATOR}" in
        numbat|qalc) ;;
        *)
            printf "\033[1;33mzsh-calcium: Unexpected value for CALCIUM_CALCULATOR. Expected 'numbat' or 'qalc' but found '%s'. Aborting.\033[0m\n" "${CALCIUM_CALCULATOR}" >&2
            return 1
            ;;
    esac



    ######## actual function definitions ########


    function _calcium_accept_line() {
        emulate -L zsh
        setopt localoptions no_unset warncreateglobal extended_glob no_short_loops no_auto_pushd
        local match mbegin mend # prevent creation of global variables by following line
        if [[ "$BUFFER" =~ "^([[:space:]]*=)([[:space:]]{$CALCIUM_REQUIRE_SPACE,})(.*)" ]]; then
            local prefix="${match[1]}"          # leading whitespace and first '='
            local whitespace="${match[2]}"      # whitespace after the first '=', may be empty
            local expr_raw="${match[3]}"        # actual value
            typeset -g _CALCIUM_ORIGINAL_BUFFER="$BUFFER" # save the original buffer (this will be put in the history)

            # substitution of standalone underscores for most recent result
            # Replace only a `_` that is not adjacent to an alphanumeric or another `_`,
            # so identifiers like speed_of_light and literals like 1_000 stay untouched.
            local expr_after_subst="" current_char="" prev_char="" next_char=""
            local -i i
            for (( i = 1; i <= ${#expr_raw}; i++ )); do
                current_char="${expr_raw[i]}"
                next_char="${expr_raw[i+1]}"      # empty at the end of the string
                if [[ "$current_char" == _ && "$prev_char" != [[:alnum:]_] && "$next_char" != [[:alnum:]_] ]]; then
                    if [[ -z "${_CALCIUM_LAST_RESULT:-}" ]]; then
                        unset _CALCIUM_ORIGINAL_BUFFER
                        zle -M 'No previous result available to substitute for `_`.'
                        return 1    # return without calling _calcium_orig_accept_line, meaning pressing enter has no effect
                                    # apart from being shown this error message. The user will then have to edit the buffer
                                    # before being able to actually run it.
                    else
                        expr_after_subst+="($_CALCIUM_LAST_RESULT)"
                    fi
                else
                    expr_after_subst+="$current_char"
                fi
                prev_char="$current_char"
            done

            # Reassemble with quoted expression and insert a space if necessary
            BUFFER="${prefix}${whitespace:- }${(q-)expr_after_subst}"

            local tmp_result
            if tmp_result="$(_calcium_precompute_for_future_substitution "${expr_after_subst}")"; then
                typeset -g _CALCIUM_LAST_RESULT="${tmp_result}"
            fi
        fi
        zle _calcium_orig_accept_line
    }

    function '='() {
        if (( ! $+commands[${CALCIUM_CALCULATOR}] )); then
            printf "\033[1;33mzsh-calcium: '%s' was not found in PATH.\n%s\n%s\n%s\n\033[0m\n" "${CALCIUM_CALCULATOR}" \
                "Install ${CALCIUM_CALCULATOR} or set the variable CALCIUM_CALCULATOR in your .zshrc if" \
                "you want to use zsh-calcium with a different calculator." \
                "Available choices for CALCIUM_CALCULATOR: numbat, qalc" >&2
            return 1
        fi
        case "${CALCIUM_CALCULATOR}" in
            numbat)
                # the space prevents expressions like '-3 + 5' from being treated as a flag
                numbat --pretty-print=always -e " $1"
                ;;
            qalc)
                qalc --color "$1"
                ;;
            *)
                printf "\033[1;33mzsh-calcium: Unexpected value for CALCIUM_CALCULATOR. Expected 'numbat' or 'qalc' but found '%s'. Aborting.\033[0m\n" "${CALCIUM_CALCULATOR}" >&2
                return 1
                ;;
        esac
    }


    function _calcium_precompute_for_future_substitution() {
        case "${CALCIUM_CALCULATOR}" in
            numbat)
                # the space prevents expressions like '-3 + 5' from being treated as a flag
                numbat --pretty-print=never --color=never -e " $1" 2>/dev/null
                ;;
            qalc)
                qalc -t "$1" 2>/dev/null
                ;;
            *)
                return 1
                ;;
        esac
    }


    # zsh calls this function (possibly among others by other plugins) and saves to history iff none
    # of the zshaddhistory hook functions return a non-zero status
    function _calcium_history() {
        # return 1 iff the command is a calcium command, which tells zsh to not save it
        # (because we take care of saving to history ourselves, as zsh would save the buffer
        # as it was executed, not as it was entered).
        return ${+_CALCIUM_ORIGINAL_BUFFER}
    }


    function _calcium_preexec() {
        emulate -L zsh
        setopt localoptions no_unset warncreateglobal extended_glob no_short_loops no_auto_pushd
        if (( ${+_CALCIUM_ORIGINAL_BUFFER} )); then
            if [[ -o hist_ignore_space && "${_CALCIUM_ORIGINAL_BUFFER[1]}" == ' ' ]]; then
                # The user asked for this line to be kept out of the history.
                # See CALCIUM_HIST_IGNORE_SPACE_MODE at the top of this file.
                if [[ "${CALCIUM_HIST_IGNORE_SPACE_MODE}" == session ]]; then
                    # Add ' *' to HISTORY_IGNORE (once), so that the line is kept in memory
                    # but not written to the history file.
                    if [[ "${HISTORY_IGNORE-}" != *'| *)' && "${HISTORY_IGNORE-}" != '( *)' ]]; then
                        typeset -g HISTORY_IGNORE="(${HISTORY_IGNORE:+$HISTORY_IGNORE|} *)"
                    fi
                    print -rs -- "$_CALCIUM_ORIGINAL_BUFFER"
                fi
                # mode 'discard': deliberately do nothing, the line is not recorded anywhere.
            else
                print -rs -- "$_CALCIUM_ORIGINAL_BUFFER"
            fi
            if [[ -o inc_append_history || -o share_history || -o inc_append_history_time ]]; then
                fc -AI  # Append new history entries from the current shell's in-memory history
                        # to the history file, without writing entries that have already been
                        # appended by a previous incremental write.
            fi
        fi
        unset _CALCIUM_ORIGINAL_BUFFER
        return 0
    }



    ######## register these functions ########

    if (( ! ${+widgets[_calcium_orig_accept_line]} )); then
    zle -A accept-line _calcium_orig_accept_line
    fi
    zle -N accept-line _calcium_accept_line

    autoload -Uz add-zsh-hook
    add-zsh-hook preexec _calcium_preexec
    add-zsh-hook zshaddhistory _calcium_history




    ######## support zsh-syntax-highlighting #######

    # Optional highlighting for zsh-syntax-highlighting
    # (https://github.com/zsh-users/zsh-syntax-highlighting). It colours calculator lines,
    # i.e. lines of the form `= <expression>`, so that they stand out from ordinary commands.
    # fast-syntax-highlighting is not supported.
    #
    # Enabling: this is NOT automatic. Add `calcium` to the highlighter list in your .zshrc, e.g.
    #     typeset -ga ZSH_HIGHLIGHT_HIGHLIGHTERS=(main calcium brackets)
    # Keep `calcium` after `main`: when several highlighters colour the same text, the
    # later one wins, so otherwise `main` would paint over it.
    #
    # What is highlighted: only a line starting with optional whitespace, then `=`, then at
    # least one whitespace character. This is the same shape that the accept-line widget
    # treats as a calculation, so a line is coloured exactly when Enter will evaluate it.
    # The `=` and the expression get separate styles:
    #     calcium_eq    the `=`            (default: fg=magenta,bold)
    #     calcium_arg   the expression     (default: fg=magenta)
    #
    # Customising: set the styles in your .zshrc like any other zsh-syntax-highlighting style:
    #     typeset -A ZSH_HIGHLIGHT_STYLES
    #     ZSH_HIGHLIGHT_STYLES[calcium_eq]='fg=cyan,bold'
    #     ZSH_HIGHLIGHT_STYLES[calcium_arg]='fg=cyan'
    # The defaults above are only applied if you have not set a style yourself.

    function _zsh_highlight_highlighter_calcium_predicate() {
        # using something like [[ $BUFFER =~ '^[[:space:]]*=' ]] here would lead to problems,
        # as the next normal command line would still be highlighted in magenta where the
        # equals sign was
        return 0
    }


    function _zsh_highlight_highlighter_calcium_paint() {
        emulate -L zsh
        setopt localoptions no_unset warncreateglobal extended_glob no_short_loops no_auto_pushd
        local match mbegin mend # prevent creation of global variables by following line
        if [[ "$BUFFER" =~ "^[[:space:]]*(=)([[:space:]]{$CALCIUM_REQUIRE_SPACE,}.*)" ]]; then
            : ${ZSH_HIGHLIGHT_STYLES[calcium_eq]:=fg=magenta,bold}
            : ${ZSH_HIGHLIGHT_STYLES[calcium_arg]:=fg=magenta}
            _zsh_highlight_add_highlight $(( ${mbegin[1]} - 1 )) ${mend[1]} calcium_eq
            _zsh_highlight_add_highlight $(( ${mbegin[2]} - 1 )) ${mend[2]} calcium_arg
        fi
    }

}

# restore temporarily changed options
(( ${#calcium_sourcetime_zsh_options} )) && setopt ${calcium_sourcetime_zsh_options[@]}
'builtin' 'unset' 'calcium_sourcetime_zsh_options'



# related honorable mentions:
# https://www.zsh.org/mla/users/2026/msg00021.html
# https://vincent.bernat.ch/en/blog/2026-zsh-calculator
