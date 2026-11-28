using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.Loader;
using Godot;
using Godot.Bridge;

namespace MoodGDShowroom.DotNet;

public partial class CSharpAssetBridge : Node
{
    private static readonly HashSet<string> _loadedPaths = new(StringComparer.OrdinalIgnoreCase);
    private static readonly List<string> _dependencyDirs = new();
    private static bool _resolverHooked = false;

    public Godot.Collections.Dictionary LoadDynamicAssembly(string dllPath)
    {
        var result = new Godot.Collections.Dictionary
        {
            ["ok"] = false,
            ["assembly_name"] = "",
            ["already_loaded"] = false,
            ["error"] = "",
        };

        try
        {
            if (string.IsNullOrWhiteSpace(dllPath) || !File.Exists(dllPath))
            {
                result["error"] = $"Compiled C# assembly not found: {dllPath}";
                return result;
            }

            string fullPath = Path.GetFullPath(dllPath);
            if (_loadedPaths.Contains(fullPath))
            {
                result["ok"] = true;
                result["already_loaded"] = true;
                result["assembly_name"] = Path.GetFileNameWithoutExtension(fullPath);
                return result;
            }

            string dir = Path.GetDirectoryName(fullPath) ?? "";
            if (!string.IsNullOrEmpty(dir) && !_dependencyDirs.Contains(dir))
            {
                _dependencyDirs.Add(dir);
            }

            AssemblyLoadContext hostAlc = AssemblyLoadContext.GetLoadContext(typeof(CSharpAssetBridge).Assembly)
                ?? AssemblyLoadContext.Default;

            if (!_resolverHooked)
            {
                _resolverHooked = true;
                hostAlc.Resolving += ResolveDependencyAssembly;
            }

            Assembly asm = hostAlc.LoadFromAssemblyPath(fullPath);
            ScriptManagerBridge.LookupScriptsInAssembly(asm);
            _loadedPaths.Add(fullPath);

            result["ok"] = true;
            result["assembly_name"] = asm.GetName().Name ?? Path.GetFileNameWithoutExtension(fullPath);
            return result;
        }
        catch (Exception ex)
        {
            result["error"] = $"{ex.GetType().Name}: {ex.Message}";
            return result;
        }
    }

    public void ForceGcCleanup()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
        GC.Collect();
    }

    private static Assembly ResolveDependencyAssembly(AssemblyLoadContext alc, AssemblyName name)
    {
        string simple = name.Name ?? "";
        if (string.IsNullOrEmpty(simple)
            || simple.Equals("GodotSharp", StringComparison.OrdinalIgnoreCase)
            || simple.Equals("GodotSharpEditor", StringComparison.OrdinalIgnoreCase)
            || simple.Equals("GodotPlugins", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        foreach (string dir in _dependencyDirs)
        {
            string candidate = Path.Combine(dir, simple + ".dll");
            if (File.Exists(candidate))
            {
                return alc.LoadFromAssemblyPath(candidate);
            }
        }
        return null;
    }
}
