#!/usr/bin/env bash
# Alta de usuarios y grupos del dominio desde un CSV: usuario,nombre,apellido,grupo
# Cada usuario recibe una contraseña aleatoria que debe cambiar al entrar.
# Se puede repetir sin riesgo: solo crea lo que falta.
#
# Uso: sudo ./create-users.sh users.csv
set -euo pipefail

CSV="${1:?Uso: $0 users.csv}"
groups="$(samba-tool group list)"
users="$(samba-tool user list)"

while IFS=, read -r user first last group; do
    case "$user" in '' | \#*) continue ;; esac

    if ! grep -qxF "$group" <<< "$groups"; then
        samba-tool group add "$group" > /dev/null
        groups+=$'\n'"$group"
        echo "Grupo creado:   $group"
    fi

    if grep -qxF "$user" <<< "$users"; then
        echo "Ya existe:      $user"
    else
        # El sufijo asegura mayúscula, minúscula y número (política del dominio).
        password="$(openssl rand -base64 15)Aa1"
        samba-tool user add "$user" "$password" --given-name="$first" --surname="$last" \
            --must-change-at-next-login > /dev/null
        echo "Usuario creado: $user   contraseña inicial: $password"
    fi

    if ! samba-tool group listmembers "$group" | grep -qxF "$user"; then
        samba-tool group addmembers "$group" "$user" > /dev/null
        echo "                $user añadido a $group"
    fi
done < <(
    tr -d '\r' < "$CSV"
    echo
)
