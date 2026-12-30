# Runs test.lua in LuaJIT, loaded from a 64-bit lua51.dll.
param(
    [string]$AddonDir = (Split-Path $PSScriptRoot),
    [string]$Test = (Join-Path $PSScriptRoot 'test.lua'),
    [string]$LuaDll = 'C:\Program Files\obs-studio\bin\64bit\lua51.dll'
)
$source = @'
using System; using System.Runtime.InteropServices;
public static class Lj {
  const string D = @"LUA_DLL";
  const CallingConvention C = CallingConvention.Cdecl;
  [DllImport(D, CallingConvention=C)] static extern IntPtr luaL_newstate();
  [DllImport(D, CallingConvention=C)] static extern void luaL_openlibs(IntPtr L);
  [DllImport(D, CallingConvention=C)] static extern int luaL_loadstring(IntPtr L, byte[] s);
  [DllImport(D, CallingConvention=C)] static extern int lua_pcall(IntPtr L, int a, int r, int e);
  [DllImport(D, CallingConvention=C)] static extern IntPtr lua_tolstring(IntPtr L, int i, out IntPtr n);
  public static string Run(string code) {
    IntPtr L = luaL_newstate(); luaL_openlibs(L);
    int rc = luaL_loadstring(L, System.Text.Encoding.UTF8.GetBytes(code + "\0"));
    if (rc == 0) rc = lua_pcall(L, 0, 1, 0);
    IntPtr n; IntPtr p = lua_tolstring(L, -1, out n);
    byte[] b = new byte[(int)n]; if (p != IntPtr.Zero) Marshal.Copy(p, b, 0, b.Length);
    return "rc=" + rc + "\n" + System.Text.Encoding.UTF8.GetString(b);
  }
}
'@
Add-Type $source.Replace('LUA_DLL', $LuaDll)
$dir = $AddonDir.Replace('\','/') + '/'
[Lj]::Run("ADDON_DIR = [[$dir]]`n" + [IO.File]::ReadAllText($Test))
