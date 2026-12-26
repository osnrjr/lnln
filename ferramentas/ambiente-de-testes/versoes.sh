#!/usr/bin/env bash
# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# Mostra a versão de cada ferramenta e aponta as que faltam.
source "$(dirname "$(readlink -f "$0")")/ambiente.sh"
falta=0
v() {
  local nome=$1 saida; shift
  if saida=$("$@" 2>&1); then printf '%-11s %s\n' "$nome" "$(head -1 <<<"$saida")"
  else printf '%-11s FALTA\n' "$nome"; falta=1; fi
}
v Python python3 --version
v JavaScript node --version
v SQLite sqlite3 --version
v MySQL mysql --version
v PostgreSQL psql --version
v PHP php --version
v Java javac -version
v 'C#' dotnet --version
v Go go version
v Ruby ruby --version
v Rust rustc --version
v Dart dart --version
v Swift swiftc --version
exit $falta
