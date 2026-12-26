// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT
// dotnet run -- testar | comparar | comandos do registro (veja Comando.cs)
using System.Text;
using LnlnId;

Console.OutputEncoding = Console.InputEncoding = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);
return args.FirstOrDefault() switch
{
    "testar" => Testar.Rodar(),
    "comparar" => Comparar.Rodar(),
    "--filho" => Testar.Filho(args[1], args[2], args[3]),
    _ => Comando.Rodar(args, Console.Out, Console.Error),
};
