// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Foundation
import LNLN

exit(Comando.rodar(Array(CommandLine.arguments.dropFirst()), saida: { print($0) }, erros: Registro.naSaidaDeErros))
