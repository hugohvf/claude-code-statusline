#!/bin/bash
# statusline-full.sh — Full-featured statusline for Claude Code
# Shows ALL available information in a rich, boxed, multi-line format.
#
# Install: copy to ~/.claude/statusline-full.sh and configure in settings.json:
#   { "statusLine": { "type": "command", "command": "~/.claude/statusline-full.sh" } }
#
# Output format:
#   ╭────────────────────────────────────────────────────────────────╮
#   │ Claude Code v1.0.80  Opus (claude-opus-4-6)                    │
#   ├────────────────────────────────────────────────────────────────┤
#   │ Cost: $0.012 (R$0,07)  Duration: 45s  +156 -23 lines          │
#   │ ████████░░ 8%  in: 15.2k/200.0k  out: 4.5k                    │
#   │ Cache read: 2.0k (13% hit)  write: 5.0k  curr in: 8.5k  out: 1.2k │
#   ├────────────────────────────────────────────────────────────────┤
#   │ Worktree: my-feature  branch: worktree-my-feature  <- main     │
#   ├────────────────────────────────────────────────────────────────┤
#   │ Agent: security-reviewer  Vim: NORMAL  Dir: my-project         │
#   ╰────────────────────────────────────────────────────────────────╯

input=$(cat)

# ── Extract all fields from JSON ──────────────────────────────────────────────

MODEL_ID=$(echo "$input"       | jq -r '.model.id          // "unknown"')
MODEL_NAME=$(echo "$input"     | jq -r '.model.display_name // "unknown"')
VERSION=$(echo "$input"        | jq -r '.version            // ""')

CWD=$(echo "$input"            | jq -r '.workspace.current_dir // .cwd // ""')

COST=$(echo "$input"           | jq -r '.cost.total_cost_usd         // 0')
DURATION_MS=$(echo "$input"    | jq -r '.cost.total_duration_ms      // 0')
LINES_ADDED=$(echo "$input"    | jq -r '.cost.total_lines_added      // 0')
LINES_REMOVED=$(echo "$input"  | jq -r '.cost.total_lines_removed    // 0')

CTX_PCT=$(echo "$input"        | jq -r '.context_window.used_percentage      // 0' | cut -d. -f1)
CTX_SIZE=$(echo "$input"       | jq -r '.context_window.context_window_size  // 200000')
TOTAL_IN=$(echo "$input"       | jq -r '.context_window.total_input_tokens   // 0')
TOTAL_OUT=$(echo "$input"      | jq -r '.context_window.total_output_tokens  // 0')
INPUT_TOK=$(echo "$input"      | jq -r '.context_window.current_usage.input_tokens                 // 0')
OUTPUT_TOK=$(echo "$input"     | jq -r '.context_window.current_usage.output_tokens                // 0')
CACHE_WRITE=$(echo "$input"    | jq -r '.context_window.current_usage.cache_creation_input_tokens  // 0')
CACHE_READ=$(echo "$input"     | jq -r '.context_window.current_usage.cache_read_input_tokens      // 0')
EXCEEDS=$(echo "$input"        | jq -r '.exceeds_200k_tokens // false')

VIM_MODE=$(echo "$input"       | jq -r '.vim.mode   // ""')
AGENT_NAME=$(echo "$input"     | jq -r '.agent.name // ""')

WT_NAME=$(echo "$input"        | jq -r '.worktree.name            // ""')
WT_BRANCH=$(echo "$input"      | jq -r '.worktree.branch          // ""')
WT_ORIG_BRANCH=$(echo "$input" | jq -r '.worktree.original_branch // ""')

# ── USD→BRL conversion (cached 24h, offline-safe) ────────────────────────────
BRL_CACHE="/tmp/statusline-usd-brl"
BRL_CACHE_MAX_AGE=86400
BRL_FALLBACK="5.70"

get_usd_brl() {
    local stale=true
    if [ -f "$BRL_CACHE" ]; then
        local age
        age=$(($(date +%s) - $(stat -c %Y "$BRL_CACHE" 2>/dev/null \
            || stat -f %m "$BRL_CACHE" 2>/dev/null || echo 0)))
        [ "$age" -le "$BRL_CACHE_MAX_AGE" ] && stale=false
    fi
    if $stale; then
        local rate
        rate=$(curl -sf --max-time 2 \
            "https://economia.awesomeapi.com.br/json/last/USD-BRL" 2>/dev/null \
            | jq -r '.USDBRL.bid // empty' 2>/dev/null)
        if [ -n "$rate" ]; then
            echo "$rate" > "$BRL_CACHE"
        else
            [ ! -f "$BRL_CACHE" ] && echo "$BRL_FALLBACK" > "$BRL_CACHE"
        fi
    fi
    cat "$BRL_CACHE"
}

USD_BRL=$(get_usd_brl)
COST_BRL=$(awk "BEGIN { printf \"%.2f\", $COST * $USD_BRL }")

# ── Helpers ───────────────────────────────────────────────────────────────────

fmt_tokens() {
    local n="$1"
    if [ "$n" -ge 1000000 ]; then
        awk "BEGIN { printf \"%.1fM\", $n / 1000000 }"
    elif [ "$n" -ge 1000 ]; then
        awk "BEGIN { printf \"%.1fk\", $n / 1000 }"
    else
        echo "$n"
    fi
}

fmt_duration() {
    local ms="$1"
    local total_s=$((ms / 1000))
    local h=$((total_s / 3600))
    local m=$(((total_s % 3600) / 60))
    local s=$((total_s % 60))
    if [ "$h" -gt 0 ]; then
        echo "${h}h ${m}m ${s}s"
    elif [ "$m" -gt 0 ]; then
        echo "${m}m ${s}s"
    else
        echo "${s}s"
    fi
}

# ── ANSI colours ──────────────────────────────────────────────────────────────
RESET='\033[0m'
BOLD='\033[1m'
DIM='\033[2m'

RED='\033[31m'
GREEN='\033[32m'
MAGENTA='\033[35m'
WHITE='\033[37m'

BRIGHT_RED='\033[91m'
BRIGHT_GREEN='\033[92m'
BRIGHT_YELLOW='\033[93m'
BRIGHT_BLUE='\033[94m'
BRIGHT_MAGENTA='\033[95m'
BRIGHT_CYAN='\033[96m'

BG_RED='\033[41m'

# Context bar colour
if   [ "$CTX_PCT" -ge 90 ]; then BAR_COLOR="$BRIGHT_RED"
elif [ "$CTX_PCT" -ge 70 ]; then BAR_COLOR="$BRIGHT_YELLOW"
else                              BAR_COLOR="$BRIGHT_GREEN"
fi

# 10-block progress bar
FILLED=$((CTX_PCT / 10)); EMPTY=$((10 - FILLED))
printf -v FILL "%${FILLED}s"; printf -v PAD "%${EMPTY}s"
BAR="${FILL// /█}${PAD// /░}"

# ── Formatted values ──────────────────────────────────────────────────────────
COST_FMT=$(printf '$%.3f' "$COST")
COST_BRL_FMT=$(echo "$COST_BRL" | sed 's/\./,/')
DURATION_FMT=$(fmt_duration "$DURATION_MS")

CTX_SIZE_K=$(fmt_tokens "$CTX_SIZE")
TOTAL_IN_K=$(fmt_tokens "$TOTAL_IN")
TOTAL_OUT_K=$(fmt_tokens "$TOTAL_OUT")
INPUT_TOK_K=$(fmt_tokens "$INPUT_TOK")
OUTPUT_TOK_K=$(fmt_tokens "$OUTPUT_TOK")
CACHE_WRITE_K=$(fmt_tokens "$CACHE_WRITE")
CACHE_READ_K=$(fmt_tokens "$CACHE_READ")

DIR_NAME="${CWD##*/}"
VERSION_STR=""
[ -n "$VERSION" ] && VERSION_STR=" v${VERSION}"

# Cache hit %
TOTAL_INPUT_ALL=$((INPUT_TOK + CACHE_READ + CACHE_WRITE))
if [ "$TOTAL_INPUT_ALL" -gt 0 ]; then
    CACHE_HIT_PCT=$((CACHE_READ * 100 / TOTAL_INPUT_ALL))
else
    CACHE_HIT_PCT=0
fi

# Cache hit colour
if   [ "$CACHE_HIT_PCT" -ge 70 ]; then CACHE_COLOR="$BRIGHT_GREEN"
elif [ "$CACHE_HIT_PCT" -ge 30 ]; then CACHE_COLOR="$BRIGHT_YELLOW"
else                                    CACHE_COLOR="$BRIGHT_RED"
fi

# Exceeds 200K warning tag
EXCEEDS_TAG=""
EXCEEDS_TAG_PLAIN=""
if [ "$EXCEEDS" = "true" ]; then
    EXCEEDS_TAG=" ${BOLD}${BG_RED}${WHITE} >200K ${RESET}"
    EXCEEDS_TAG_PLAIN=" >200K"
fi

# ── Build content lines ───────────────────────────────────────────────────────

# LINE A: header — model + version
HEADER_CONTENT="${BOLD}${BRIGHT_CYAN}Claude Code${VERSION_STR}${RESET}  ${BRIGHT_MAGENTA}${MODEL_NAME}${RESET} ${DIM}(${MODEL_ID})${RESET}"
HEADER_PLAIN="Claude Code${VERSION_STR}  ${MODEL_NAME} (${MODEL_ID})"

# LINE B: cost / duration / lines changed
LINES_PART=""
LINES_PLAIN=""
if [ "$LINES_ADDED" -gt 0 ] || [ "$LINES_REMOVED" -gt 0 ]; then
    LINES_PART="  ${BRIGHT_GREEN}+${LINES_ADDED}${RESET} ${BRIGHT_RED}-${LINES_REMOVED}${RESET} ${DIM}lines${RESET}"
    LINES_PLAIN="  +${LINES_ADDED} -${LINES_REMOVED} lines"
fi
LINE_B="${DIM}Cost:${RESET} ${BRIGHT_YELLOW}${BOLD}${COST_FMT}${RESET} ${DIM}(R\$${COST_BRL_FMT})${RESET}  ${DIM}Duration:${RESET} ${BRIGHT_CYAN}${DURATION_FMT}${RESET}${LINES_PART}"
LINE_B_PLAIN="Cost: ${COST_FMT} (R\$${COST_BRL_FMT})  Duration: ${DURATION_FMT}${LINES_PLAIN}"

# LINE C: context window progress bar
LINE_C="${BAR_COLOR}${BAR}${RESET} ${BOLD}${BAR_COLOR}${CTX_PCT}%${RESET}${EXCEEDS_TAG}  ${DIM}in:${RESET} ${BRIGHT_CYAN}${TOTAL_IN_K}${RESET}${DIM}/${RESET}${CTX_SIZE_K}  ${DIM}out:${RESET} ${BRIGHT_CYAN}${TOTAL_OUT_K}${RESET}"
LINE_C_PLAIN="${BAR} ${CTX_PCT}%${EXCEEDS_TAG_PLAIN}  in: ${TOTAL_IN_K}/${CTX_SIZE_K}  out: ${TOTAL_OUT_K}"

# LINE D: cache breakdown
LINE_D="${DIM}Cache read:${RESET} ${CACHE_COLOR}${CACHE_READ_K} (${CACHE_HIT_PCT}% hit)${RESET}  ${DIM}write:${RESET} ${MAGENTA}${CACHE_WRITE_K}${RESET}  ${DIM}curr in:${RESET} ${INPUT_TOK_K}  ${DIM}out:${RESET} ${OUTPUT_TOK_K}"
LINE_D_PLAIN="Cache read: ${CACHE_READ_K} (${CACHE_HIT_PCT}% hit)  write: ${CACHE_WRITE_K}  curr in: ${INPUT_TOK_K}  out: ${OUTPUT_TOK_K}"

# LINE E: worktree info (only shown when inside a worktree)
LINE_E=""
LINE_E_PLAIN=""
if [ -n "$WT_NAME" ]; then
    WT_ARROW=""
    WT_ARROW_PLAIN=""
    if [ -n "$WT_ORIG_BRANCH" ]; then
        WT_ARROW="  ${DIM}<-${RESET} ${BRIGHT_BLUE}${WT_ORIG_BRANCH}${RESET}"
        WT_ARROW_PLAIN="  <- ${WT_ORIG_BRANCH}"
    fi
    LINE_E="${DIM}Worktree:${RESET} ${BOLD}${BRIGHT_YELLOW}${WT_NAME}${RESET}  ${DIM}branch:${RESET} ${BRIGHT_BLUE}${WT_BRANCH}${RESET}${WT_ARROW}"
    LINE_E_PLAIN="Worktree: ${WT_NAME}  branch: ${WT_BRANCH}${WT_ARROW_PLAIN}"
fi

# LINE F: agent / vim mode / current dir (only non-empty fields)
LINE_F_PARTS=""
LINE_F_PLAIN_PARTS=""

if [ -n "$AGENT_NAME" ]; then
    LINE_F_PARTS="${DIM}Agent:${RESET} ${BOLD}${BRIGHT_MAGENTA}${AGENT_NAME}${RESET}"
    LINE_F_PLAIN_PARTS="Agent: ${AGENT_NAME}"
fi

if [ -n "$VIM_MODE" ]; then
    SEP=""; SEP_PLAIN=""
    [ -n "$LINE_F_PARTS" ] && SEP="  " && SEP_PLAIN="  "
    LINE_F_PARTS="${LINE_F_PARTS}${SEP}${DIM}Vim:${RESET} ${BOLD}${GREEN}${VIM_MODE}${RESET}"
    LINE_F_PLAIN_PARTS="${LINE_F_PLAIN_PARTS}${SEP_PLAIN}Vim: ${VIM_MODE}"
fi

if [ -n "$DIR_NAME" ]; then
    SEP=""; SEP_PLAIN=""
    [ -n "$LINE_F_PARTS" ] && SEP="  " && SEP_PLAIN="  "
    LINE_F_PARTS="${LINE_F_PARTS}${SEP}${DIM}Dir:${RESET} ${BRIGHT_CYAN}${DIR_NAME}${RESET}"
    LINE_F_PLAIN_PARTS="${LINE_F_PLAIN_PARTS}${SEP_PLAIN}Dir: ${DIR_NAME}"
fi

LINE_F="$LINE_F_PARTS"
LINE_F_PLAIN="$LINE_F_PLAIN_PARTS"

# ── Compute box width ──────────────────────────────────────────────────────────
max_len() {
    local max=0
    for s in "$@"; do
        local len=${#s}
        [ "$len" -gt "$max" ] && max=$len
    done
    echo "$max"
}

PLAIN_LINES=("$HEADER_PLAIN" "$LINE_B_PLAIN" "$LINE_C_PLAIN" "$LINE_D_PLAIN")
[ -n "$LINE_E_PLAIN" ] && PLAIN_LINES+=("$LINE_E_PLAIN")
[ -n "$LINE_F_PLAIN" ] && PLAIN_LINES+=("$LINE_F_PLAIN")

INNER_W=$(max_len "${PLAIN_LINES[@]}")
[ "$INNER_W" -lt 60 ] && INNER_W=60
BOX_W=$((INNER_W + 4))

printf -v H_LINE "%$((BOX_W - 2))s"; H_LINE="${H_LINE// /─}"

# ── Render helpers ─────────────────────────────────────────────────────────────

# print_box_line <coloured_content> <plain_content>
# Prints a single box line, right-padding to the computed width.
print_box_line() {
    local coloured="$1"
    local plain="$2"
    local content_len=${#plain}
    local padding=$(( INNER_W - content_len ))
    printf -v PAD_STR "%${padding}s"
    printf "${DIM}│${RESET} ${coloured}${PAD_STR} ${DIM}│${RESET}\n"
}

print_sep_line() {
    printf "${DIM}├${H_LINE}┤${RESET}\n"
}

# ── Render the box ─────────────────────────────────────────────────────────────
printf "${DIM}╭${H_LINE}╮${RESET}\n"

print_box_line "$HEADER_CONTENT" "$HEADER_PLAIN"
print_sep_line
print_box_line "$LINE_B" "$LINE_B_PLAIN"
print_box_line "$LINE_C" "$LINE_C_PLAIN"
print_box_line "$LINE_D" "$LINE_D_PLAIN"

if [ -n "$LINE_E" ]; then
    print_sep_line
    print_box_line "$LINE_E" "$LINE_E_PLAIN"
fi

if [ -n "$LINE_F" ]; then
    print_sep_line
    print_box_line "$LINE_F" "$LINE_F_PLAIN"
fi

printf "${DIM}╰${H_LINE}╯${RESET}\n"
