#!/bin/bash
# Statusline compacta — Claude Code
# Mostra as informações essenciais em uma única linha minimalista.
#
# Instalar: copie para ~/.claude/statusline-compact.sh e configure em settings.json:
#   { "statusLine": { "type": "command", "command": "~/.claude/statusline-compact.sh" } }
#
# Formato: Opus | $0.012 | ctx:8% | NORMAL | agent:security-reviewer | wt:my-feature

input=$(cat)

# ── Dados básicos ──
MODEL=$(echo "$input" | jq -r '.model.display_name // "unknown"')
COST=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
VIM_MODE=$(echo "$input" | jq -r '.vim.mode // empty')
AGENT_NAME=$(echo "$input" | jq -r '.agent.name // empty')
WORKTREE_NAME=$(echo "$input" | jq -r '.worktree.name // empty')
EXCEEDS=$(echo "$input" | jq -r '.exceeds_200k_tokens // false')

# ── Cores ──
CYAN='\033[36m'
YELLOW='\033[33m'
GREEN='\033[32m'
RED='\033[31m'
DIM='\033[2m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Cor do contexto baseada no uso ──
if [ "$PCT" -ge 90 ]; then
    CTX_COLOR="$RED$BOLD"
elif [ "$PCT" -ge 70 ]; then
    CTX_COLOR="$YELLOW"
else
    CTX_COLOR="$GREEN"
fi

# ── Formatar custo ──
COST_FMT=$(printf '$%.3f' "$COST")

# ── Montar segmentos ──
PARTS=()

# Modelo (sempre presente)
PARTS+=("${CYAN}${MODEL}${RESET}")

# Custo (sempre presente)
PARTS+=("${YELLOW}${COST_FMT}${RESET}")

# Contexto (sempre presente; vermelho em alerta)
CTX_LABEL="${CTX_COLOR}ctx:${PCT}%${RESET}"
if [ "$EXCEEDS" = "true" ]; then
    CTX_LABEL="${CTX_LABEL} ${RED}${BOLD}>200K${RESET}"
fi
PARTS+=("$CTX_LABEL")

# Modo Vim (apenas se ativo)
if [ -n "$VIM_MODE" ]; then
    PARTS+=("${DIM}${VIM_MODE}${RESET}")
fi

# Nome do agente (apenas se ativo)
if [ -n "$AGENT_NAME" ]; then
    PARTS+=("${DIM}agent:${RESET}${AGENT_NAME}")
fi

# Nome da worktree (apenas se ativa)
if [ -n "$WORKTREE_NAME" ]; then
    PARTS+=("${DIM}wt:${RESET}${WORKTREE_NAME}")
fi

# ── Unir segmentos com separador ──
SEP=" ${DIM}|${RESET} "
LINE=""
for part in "${PARTS[@]}"; do
    if [ -z "$LINE" ]; then
        LINE="$part"
    else
        LINE="${LINE}${SEP}${part}"
    fi
done

echo -e "$LINE"
