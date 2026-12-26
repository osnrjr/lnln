# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# Uso: source ambiente.sh — põe o Dart no PATH e guarda todos os caches em $LNLN_F, fora do projeto
export LNLN_F="${LNLN_FERRAMENTAS:-$HOME/lnln-ferramentas}"
export PATH="$LNLN_F/dart-sdk/bin:$PATH"
export GOPATH="$LNLN_F/cache/go" GOCACHE="$LNLN_F/cache/go-build" CARGO_HOME="$LNLN_F/cache/cargo" CARGO_TARGET_DIR="$LNLN_F/cache/rust"
export NUGET_PACKAGES="$LNLN_F/cache/nuget" DOTNET_CLI_HOME="$LNLN_F/cache/dotnet" DOTNET_CLI_TELEMETRY_OPTOUT=1
export GEM_HOME="$LNLN_F/cache/gem"
export PUB_CACHE="$LNLN_F/cache/pub" GOTOOLCHAIN=local GOTELEMETRY=off
