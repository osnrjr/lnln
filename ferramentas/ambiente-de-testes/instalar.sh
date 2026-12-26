#!/usr/bin/env bash
# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# Verifica, instala ou atualiza as ferramentas de teste do LNLN e anota o que acrescentou. Veja o LEIA-ME.md.
# Uso: ./instalar.sh            verifica, mostra o que fará e pede confirmação
#      ./instalar.sh --verificar   só verifica
set -euo pipefail
AQUI=$(dirname "$(readlink -f "$0")")
source "$AQUI/ambiente.sh"

. /etc/os-release
[ "$ID" = ubuntu ] || { echo "Este instalador é só para Ubuntu. Nos demais sistemas, use a tabela do README do projeto."; exit 1; }
[ "$VERSION_ID" = 26.04 ] || echo "Aviso: feito para o Ubuntu 26.04; aqui é o $VERSION_ID."
if [ "${1:-}" != --verificar ]; then mkdir -p "$LNLN_F"; fi
if [ -d "$LNLN_F" ]; then cd "$LNLN_F"; fi      # ferramentas e anotações ficam fora do projeto

FERRAMENTAS=(      # nome|pacotes do Ubuntu|a quem o motor atende (nada disso é instalado)
  'Python|python3|Django, Flask, FastAPI'
  'JavaScript|nodejs|TypeScript; Express, NestJS, Next.js, React, Vue, Angular, React Native'
  'SQLite|sqlite3|banco de dados, usado por qualquer linguagem'
  'MySQL|mysql-server|banco de dados, usado por qualquer linguagem'
  'PostgreSQL|postgresql|banco de dados, usado por qualquer linguagem'
  'PHP|php-cli php-sqlite3|Laravel, Symfony, CodeIgniter, WordPress'
  'Java|default-jdk-headless|Kotlin e Scala; Spring Boot, Quarkus, Ktor, Android'
  'C#|dotnet-sdk-10.0|F# e VB.NET; ASP.NET Core, Blazor, .NET MAUI'
  'Go|golang-go|net/http, Gin, Echo, Fiber, Chi'
  'Ruby|ruby|Ruby on Rails, Sinatra'
  'Rust|rustc cargo|Axum, Actix Web, Rocket, Warp, Leptos, Yew, Dioxus, Tauri'
  'Swift|swiftlang|SwiftUI, Vapor'
  'unzip|unzip|auxiliar: abre o pacote do Dart'
)
DART=https://storage.googleapis.com/dart-archive/channels/stable/release

lista() { dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1=="ii"{print $2}' | sort -u; }
versao() { LC_ALL=C apt-cache policy "$1" | awk -v c="$2:" '$1==c{print $2}'; }     # Installed ou Candidate

[ "${1:-}" = --verificar ] || { echo "Consultando as versões mais recentes..."; sudo apt-get update -qq; }

echo; echo "O QUE SERÁ TESTADO, E QUEM O MOTOR ATENDE (os frameworks não são instalados)"
for f in "${FERRAMENTAS[@]}" 'Dart|dart-sdk|Flutter'; do
  IFS='|' read -r nome _ atende <<<"$f"; printf '%-11s %s\n' "$nome" "$atende"
done
echo

INSTALAR=(); ATUALIZAR=()
linha() { printf '%-11s %-22s %-30s %s\n' "$@"; }
linha FERRAMENTA PACOTE INSTALADA SITUAÇÃO
for f in "${FERRAMENTAS[@]}"; do
  IFS='|' read -r nome pacotes _ <<<"$f"
  for p in $pacotes; do
    i=$(versao "$p" Installed); c=$(versao "$p" Candidate)
    if [ -z "$c" ] || [ "$c" = '(none)' ]; then echo "Pacote não encontrado no Ubuntu: $p"; exit 1; fi
    if [ -z "$i" ] || [ "$i" = '(none)' ]; then INSTALAR+=("$p"); linha "$nome" "$p" - "instalar $c"
    elif dpkg --compare-versions "$i" lt "$c"; then ATUALIZAR+=("$p"); linha "$nome" "$p" "$i" "atualizar para $c"
    else linha "$nome" "$p" "$i" "em dia"; fi
  done
done

# Dependências que este instalador trouxe antes (ex.: o JDK por trás do default-jdk-headless)
if [ -s instalados.txt ]; then
  mapfile -t N < <(LC_ALL=C apt-get install -s --only-upgrade $(comm -12 <(lista) <(sort -u instalados.txt)) 2>/dev/null \
    | awk '$1=="Inst"{print $2}' | sort -u | comm -12 - <(sort -u instalados.txt))
  for p in "${N[@]}"; do
    [[ " ${ATUALIZAR[*]-} " == *" $p "* ]] || { ATUALIZAR+=("$p"); linha dependência "$p" "$(versao "$p" Installed)" "atualizar"; }
  done
fi

D_TEM=$(cat dart-sdk/version 2>/dev/null || true)
D_NOVA=$(curl -fsS -m 20 "$DART/latest/VERSION" | sed -nE 's/.*"version": *"([0-9.]+)".*/\1/p' || true)
D_FAZER=
if [ -z "$D_NOVA" ]; then linha Dart dart-sdk "${D_TEM:--}" "não consegui consultar a versão"; [ -n "$D_TEM" ] || exit 1
elif [ -z "$D_TEM" ]; then D_FAZER=1; linha Dart dart-sdk - "instalar $D_NOVA"
elif dpkg --compare-versions "$D_TEM" lt "$D_NOVA"; then D_FAZER=1; linha Dart dart-sdk "$D_TEM" "atualizar para $D_NOVA"
else linha Dart dart-sdk "$D_TEM" "em dia"; fi

[ "${1:-}" != --verificar ] || exit 0
if [ $((${#INSTALAR[@]} + ${#ATUALIZAR[@]})) -eq 0 ] && [ -z "$D_FAZER" ]; then echo "Tudo em dia. Nada a fazer."; exit 0; fi
read -r -p "Continuar? [s/N] " r
[[ "$r" == [sS]* ]] || { echo "Nada foi alterado."; exit 0; }

if [ $((${#INSTALAR[@]} + ${#ATUALIZAR[@]})) -gt 0 ]; then
  ANTES=$(lista)
  anotar() {      # soma só os pacotes NOVOS ao que já estava anotado; atualizado não entra
    touch instalados.txt
    { cat instalados.txt; comm -13 <(echo "$ANTES") <(lista); } | sort -u > instalados.tmp
    mv instalados.tmp instalados.txt
  }
  trap anotar EXIT
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${INSTALAR[@]}" "${ATUALIZAR[@]}"
  anotar; trap - EXIT
  sudo apt-get clean
  for b in mysql-server:mysql postgresql:postgresql; do      # banco recém-instalado fica desligado
    if [[ " ${INSTALAR[*]-} " == *" ${b%%:*} "* ]]; then sudo systemctl disable --now "${b##*:}" || echo "Aviso: não consegui desligar ${b##*:}."; fi
  done
fi

if [ -n "$D_FAZER" ]; then
  Z=dartsdk-linux-x64-release.zip
  curl -fL --progress-bar -o "$Z" "$DART/$D_NOVA/sdk/$Z"
  curl -fsS "$DART/$D_NOVA/sdk/$Z.sha256sum" | sha256sum -c -
  rm -rf -- dart-sdk
  unzip -q "$Z"
  rm -- "$Z"
fi

echo; "$AQUI/versoes.sh"
