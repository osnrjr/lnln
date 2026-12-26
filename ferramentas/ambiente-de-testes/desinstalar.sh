#!/usr/bin/env bash
# Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
# SPDX-License-Identifier: MIT
# Remove só o que o instalar.sh anotou. O apt mostra a lista e pede confirmação. Veja o LEIA-ME.md.
set -euo pipefail
source "$(dirname "$(readlink -f "$0")")/ambiente.sh"
cd "$LNLN_F" 2>/dev/null || { echo "Nada a remover: $LNLN_F não existe."; exit 1; }
[ -f instalados.txt ] || { echo "Nada a remover: instalados.txt não existe."; exit 1; }

lista() { dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '$1=="ii"{print $2}' | sort -u; }
mapfile -t P < <(comm -12 <(lista) <(sort -u instalados.txt))

if [ "${#P[@]}" -gt 0 ]; then
  SIMULACAO=$(LC_ALL=C apt-get purge -s "${P[@]}")
  EXTRA=$(awk '$1=="Purg"||$1=="Remv"{print $2}' <<<"$SIMULACAO" | sort -u | comm -23 - <(sort -u instalados.txt))
  if [ -n "$EXTRA" ]; then
    echo "Parei: a remoção atingiria pacotes que não foram instalados daqui:"; echo "$EXTRA"; exit 1
  fi
  sudo apt-get purge "${P[@]}"
  sudo apt-get clean
fi

[ ! -d cache ] || chmod -R u+w cache        # o Go grava arquivos só de leitura
rm -rf -- dart-sdk cache dartsdk-linux-x64-release.zip
rm -- instalados.txt
cd /
rmdir -- "$LNLN_F" 2>/dev/null || true
echo "Ferramentas removidas. No WSL, o espaço só volta ao Windows depois de compactar o disco virtual."
