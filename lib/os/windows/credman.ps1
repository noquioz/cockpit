# credman.ps1 put|get|has|del <cible> : Gestionnaire d'identifiants Windows (identifiants
# génériques de l'utilisateur). put lit la valeur sur l'entrée standard, get l'écrit sur la sortie
# standard, octet pour octet (UTF-8). La valeur ne passe jamais en argument.
# Codes : 0 ok, 3 absente, 1 erreur, 2 valeur trop longue.
param(
  [Parameter(Mandatory)][ValidateSet('put', 'get', 'has', 'del')][string]$Action,
  [Parameter(Mandatory)][string]$Target
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Cockpit {
  public static class Cred {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct CREDENTIAL {
      public uint Flags; public uint Type; public string TargetName; public string Comment;
      public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
      public uint CredentialBlobSize; public IntPtr CredentialBlob; public uint Persist;
      public uint AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
    }
    [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredRead(string target, uint type, uint flags, out IntPtr cred);
    [DllImport("advapi32.dll", EntryPoint = "CredWriteW", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredWrite(ref CREDENTIAL cred, uint flags);
    [DllImport("advapi32.dll", EntryPoint = "CredDeleteW", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredDelete(string target, uint type, uint flags);
    [DllImport("advapi32.dll")]
    public static extern void CredFree(IntPtr cred);
  }
}
'@

$GENERIC = 1
$LOCAL_MACHINE = 2
$NOT_FOUND = 1168

function Read-Cred {
  $ptr = [IntPtr]::Zero
  if (-not [Cockpit.Cred]::CredRead($Target, $GENERIC, 0, [ref]$ptr)) {
    if ([Runtime.InteropServices.Marshal]::GetLastWin32Error() -eq $NOT_FOUND) { exit 3 }
    exit 1
  }
  return $ptr
}

switch ($Action) {
  'put' {
    $in = [Console]::OpenStandardInput()
    $ms = New-Object IO.MemoryStream
    $in.CopyTo($ms)
    $bytes = $ms.ToArray()
    if ($bytes.Length -eq 0) { exit 1 }
    if ($bytes.Length -gt 2560) { exit 2 }
    $blob = [Runtime.InteropServices.Marshal]::AllocHGlobal($bytes.Length)
    try {
      [Runtime.InteropServices.Marshal]::Copy($bytes, 0, $blob, $bytes.Length)
      $c = New-Object Cockpit.Cred+CREDENTIAL
      $c.Type = $GENERIC
      $c.TargetName = $Target
      $c.CredentialBlobSize = $bytes.Length
      $c.CredentialBlob = $blob
      $c.Persist = $LOCAL_MACHINE
      $c.UserName = ($Target -split ':')[-1]
      $c.Comment = 'Cockpit'
      if (-not [Cockpit.Cred]::CredWrite([ref]$c, 0)) { exit 1 }
    } finally {
      [Runtime.InteropServices.Marshal]::Copy([byte[]]::new($bytes.Length), 0, $blob, $bytes.Length)
      [Runtime.InteropServices.Marshal]::FreeHGlobal($blob)
    }
  }
  'get' {
    $ptr = Read-Cred
    try {
      $c = [Runtime.InteropServices.Marshal]::PtrToStructure($ptr, [type][Cockpit.Cred+CREDENTIAL])
      $bytes = New-Object byte[] $c.CredentialBlobSize
      [Runtime.InteropServices.Marshal]::Copy($c.CredentialBlob, $bytes, 0, $c.CredentialBlobSize)
      $out = [Console]::OpenStandardOutput()
      $out.Write($bytes, 0, $bytes.Length)
      $out.Flush()
    } finally { [Cockpit.Cred]::CredFree($ptr) }
  }
  'has' { $ptr = Read-Cred; [Cockpit.Cred]::CredFree($ptr) }
  'del' {
    if (-not [Cockpit.Cred]::CredDelete($Target, $GENERIC, 0)) {
      if ([Runtime.InteropServices.Marshal]::GetLastWin32Error() -eq $NOT_FOUND) { exit 3 }
      exit 1
    }
  }
}
exit 0
