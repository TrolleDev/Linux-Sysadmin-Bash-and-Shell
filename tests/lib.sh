#!/usr/bin/env bash
# Funciones comunes de las pruebas. Se carga con "source", no se ejecuta.

# Los fallos se apuntan en un fichero y no en una variable: así también cuentan
# los que ocurren dentro de una tubería o un subproceso.
FAILURES="$(mktemp)"

section() { printf '\n%s\n' "$1"; }
pass() { printf '  OK     %s\n' "$1"; }
fail() {
    printf '  FALLO  %s\n' "$1"
    echo "$1" >> "$FAILURES"
}

# check <descripción> <orden...>: pasa si la orden termina bien
check() {
    local desc="$1" out
    shift
    if out="$("$@" 2>&1)"; then pass "$desc"; else
        fail "$desc"
        tail -12 <<< "$out"
    fi
}

# check_fails <descripción> <orden...>: pasa si la orden falla
check_fails() {
    local desc="$1"
    shift
    if "$@" > /dev/null 2>&1; then fail "$desc"; else pass "$desc"; fi
}

# check_output <descripción> <texto esperado> <orden...>: busca un texto en la
# salida, termine bien o mal la orden
check_output() {
    local desc="$1" expected="$2" out
    shift 2
    out="$("$@" 2>&1)" || true
    if grep -qiF -- "$expected" <<< "$out"; then pass "$desc"; else
        fail "$desc (esperaba: $expected)"
        tail -12 <<< "$out"
    fi
}

summary() {
    local count
    count="$(wc -l < "$FAILURES")"
    rm -f "$FAILURES"
    echo
    if [ "$count" -gt 0 ]; then
        echo "Comprobaciones con fallo: $count"
        return 1
    fi
    echo "Todo correcto"
}
