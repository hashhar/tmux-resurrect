#!/usr/bin/env bash

# For a pane running Claude Code, prints a command that resumes the same
# session with the same config dir, model and effort. Other panes use the ps
# strategy.

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

PANE_PID="$1"

exit_safely_if_empty_ppid() {
	if [ -z "$PANE_PID" ]; then
		exit 0
	fi
}

# claude runs either as the pane process or as a child of the pane shell
claude_pid() {
	ps -ao "pid=,ppid=,comm=" |
		awk -v pane="$PANE_PID" '($1 == pane || $2 == pane) && $3 ~ /(^|\/)claude$/ { print $1; exit }'
}

# ps -E appends the environment after the arguments, so the last match wins
env_var() {
	local pid="$1"
	local name="$2"
	ps -E -ww -o command= -p "$pid" |
		tr ' ' '\n' |
		sed -n "s/^${name}=//p" |
		tail -1
}

# value of the first "--flag value" or "--flag=value" in the arguments
flag_value() {
	local flag="$1"
	shift
	while [ "$#" -gt 0 ]; do
		case "$1" in
			"$flag") echo "$2"; return ;;
			"$flag"=*) echo "${1#*=}"; return ;;
		esac
		shift
	done
}

claude_command() {
	local pid="$1"
	local config_dir="$(env_var "$pid" CLAUDE_CONFIG_DIR)"
	local anthropic_model="$(env_var "$pid" ANTHROPIC_MODEL)"
	# Claude Code keeps the current session id in <config dir>/sessions/<pid>.json
	local session_file="${config_dir:-$HOME/.claude}/sessions/${pid}.json"
	local session_id="$(sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p' "$session_file" 2>/dev/null)"
	if [ -z "$session_id" ]; then
		return 1
	fi

	local args
	read -r -a args <<< "$(ps -ww -o args= -p "$pid")"
	local model="$(flag_value --model "${args[@]}")"
	local effort="$(flag_value --effort "${args[@]}")"

	# an unset CLAUDE_CONFIG_DIR stays unset because Claude Code reads
	# ~/.claude.json only then
	local command=""
	[ -n "$config_dir" ] && command+="CLAUDE_CONFIG_DIR=$(printf '%q' "$config_dir") "
	[ -n "$anthropic_model" ] && command+="ANTHROPIC_MODEL=$(printf '%q' "$anthropic_model") "
	# "claude --resume" comes first so @resurrect-processes can match it
	command+="claude --resume $(printf '%q' "$session_id")"
	[ -n "$model" ] && command+=" --model $(printf '%q' "$model")"
	[ -n "$effort" ] && command+=" --effort $(printf '%q' "$effort")"
	echo "$command"
}

main() {
	exit_safely_if_empty_ppid
	local pid="$(claude_pid)"
	if [ -n "$pid" ] && claude_command "$pid"; then
		return
	fi
	"$CURRENT_DIR/ps.sh" "$PANE_PID"
}
main
