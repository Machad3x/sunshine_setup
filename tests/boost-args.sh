# shellcheck shell=bash
#
# Faithful reimplementation of Boost.Process v1's build_args() — the tokenizer
# Sunshine uses to split prep-cmd strings into argv on Linux (see boostorg/
# process, include/boost/process/v1/detail/posix/basic_cmd.hpp). Sunshine runs
# prep-cmds through Boost.Process without a shell, so the lifecycle tests must
# execute the generated commands exactly that way.
#
# Usage:
#   mapfile -t argv < <(build_args "$cmd")
#   "${argv[@]}"
#
# Prints one token per line. The syntax matches Boost: double-quoted spans
# (spaces inside are kept), \" escapes (replaced with "), and repeated spaces
# (collapsed). Each token loses one layer of matching outer quotes, exactly
# like make_entry() does. Note: tokens are printed one per line, so commands
# whose tokens contain newlines are not supported (none of ours do).

build_args() {
  local data=$1
  local -a tokens=()
  local in_quote=0 part="" have=0 prev=" "
  local i n=${#data} c
  for ((i = 0; i < n; i++)); do
    c=${data:i:1}
    [[ $c == '"' ]] && in_quote=$((1 - in_quote))
    if [[ $c == ' ' ]] && (( ! in_quote )); then
      if (( have )) && [[ $prev != ' ' ]]; then
        tokens+=("$(make_entry "$part")")
        part="" have=0
      fi
    else
      part+=$c
      have=1
    fi
    prev=$c
  done
  if (( have )); then
    tokens+=("$(make_entry "$part")")
  fi
  if (( ${#tokens[@]} )); then
    printf '%s\n' "${tokens[@]}"
  fi
}

# make_entry(): strip one layer of matching outer quotes, then replace \"
# with " (Boost.Process basic_cmd.hpp).
make_entry() {
  local part=$1
  if (( ${#part} >= 2 )) && [[ $part == '"'* ]] && [[ $part == *'"' ]]; then
    part=${part:1:${#part}-2}
  fi
  printf '%s' "${part//\\\"/\"}"
}