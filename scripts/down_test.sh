#!/usr/bin/env bash
# Testa o down.sh com tofu e aws simulados (não acessa a AWS nem o state).
# Uso: scripts/down_test.sh
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

# Roda uma cópia do down.sh ao lado de um knowledge-base/ vazio: o state real
# fica fora de alcance e o tofu init é sempre exercitado.
mkdir "$work_dir/bin" "$work_dir/scripts" "$work_dir/knowledge-base"
cp "$script_dir/down.sh" "$work_dir/scripts/"

cat >"$work_dir/bin/tofu" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" init "*) exit 0 ;;
  *" output -raw region") printf '%s' "$STUB_REGION_OUTPUT"; exit "$STUB_REGION_STATUS" ;;
  *" destroy") exit "$STUB_DESTROY_STATUS" ;;
  *) exit 99 ;;
esac
STUB
cat >"$work_dir/bin/aws" <<'STUB'
#!/usr/bin/env bash
while (($#)); do
  if [[ "$1" == "--region" ]]; then
    printf '%s' "$2" >"$STUB_REGION_FILE"
  fi

  shift
done
printf '%s\n' "$STUB_COLLECTIONS"
STUB
chmod +x "$work_dir/bin/tofu" "$work_dir/bin/aws"

# Nunca segue se algum comando resolver para o binário real.
for command in tofu aws; do
  resolved="$(PATH="$work_dir/bin:$PATH" bash -c "command -v $command")"

  if [[ "$resolved" != "$work_dir/bin/$command" ]]; then
    echo "ERRO: $command simulado não seria usado (resolveu para '$resolved')." >&2
    exit 2
  fi
done

failures=0

# check <descrição> <região esperada> <código esperado>
#       <saída do output> <código do output> [código do destroy] [coleções]
check() {
  local name="$1" expected_region="$2" expected_status="$3" status=0 region
  : >"$work_dir/region"

  PATH="$work_dir/bin:$PATH" STUB_REGION_FILE="$work_dir/region" \
    STUB_REGION_OUTPUT="$4" STUB_REGION_STATUS="$5" \
    STUB_DESTROY_STATUS="${6:-0}" STUB_COLLECTIONS="${7:-}" \
    "$work_dir/scripts/down.sh" </dev/null >"$work_dir/log" 2>&1 || status=$?
  region="$(cat "$work_dir/region")"

  if [[ "$region" == "$expected_region" && "$status" == "$expected_status" ]]; then
    echo "ok: $name"
  else
    echo "FALHOU: $name (região '$region', código $status)"
    failures=$((failures + 1))
  fi
}

# Aviso real do OpenTofu 1.13 para state sem outputs: vai para o stdout, com
# código de saída 0.
no_outputs=$'\e[33m╷\e[0m\n│ Warning: No outputs found\n│ The state file either has no outputs defined\n╵'

check "usa a região do state" "eu-west-1" 0 "eu-west-1" 0
check "aceita região com três partes" "us-gov-west-1" 0 "us-gov-west-1" 0
check "state sem outputs usa a região padrão" "us-east-1" 0 "$no_outputs" 0
check "aceita prefixo de partição longo" "eusc-de-east-1" 0 "eusc-de-east-1" 0
check "recusa texto depois da região" "us-east-1" 0 "eu-west-1 aviso" 0
check "saída vazia usa a região padrão" "us-east-1" 0 "" 0
check "erro no output usa a região padrão" "us-east-1" 0 "" 1
check "ignora a saída quando o output falha" "us-east-1" 0 "eu-west-1" 1
check "coleção restante falha, mesmo com state vazio" "us-east-1" 1 "$no_outputs" 0 0 "fl-rag ACTIVE"
check "repassa o código do destroy" "us-east-1" 3 "us-east-1" 0 3
check "coleção restante prevalece sobre o destroy" "us-east-1" 1 "us-east-1" 0 3 "fl-rag ACTIVE"

exit "$((failures > 0))"
