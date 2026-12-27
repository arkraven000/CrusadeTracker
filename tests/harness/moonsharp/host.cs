// Runs a Lua script on MoonSharp, the interpreter Tabletop Simulator uses.
// Usage: host.exe compat.lua script.lua [arguments]   (see scripts/moonsharp.js)
using System;
using System.Text;
using MoonSharp.Interpreter;
using MoonSharp.Interpreter.Loaders;

class Host
{
    static int Main(string[] args)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        var script = new Script(CoreModules.Preset_Complete);
        script.Options.DebugPrint = Console.WriteLine;
        script.Options.ScriptLoader = new FileSystemScriptLoader { ModulePaths = new[] { "./?.lua" } };
        var arg = new Table(script);
        for (int i = 0; i < args.Length; i++) arg[i] = args[i];
        script.Globals["arg"] = arg;
        try { script.DoFile(args[0]); return 0; }
        catch (InterpreterException e) { Console.WriteLine(e.DecoratedMessage ?? e.Message); return 1; }
    }
}
