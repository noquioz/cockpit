# path.ps1 add|remove <dossier> : ajoute ou retire un dossier du PATH de l'utilisateur.
# Lecture brute du registre : les entrées comme %USERPROFILE% restent telles quelles.
param([Parameter(Mandatory)][string]$Action, [Parameter(Mandatory)][string]$Dir)
$ErrorActionPreference = 'Stop'
$key = Get-Item -Path 'HKCU:\Environment'
$raw = $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
$parts = @($raw -split ';' | Where-Object { $_ -ne '' })
switch ($Action) {
  'add' { if ($parts -notcontains $Dir) { $parts += $Dir } else { exit 0 } }
  'remove' { if ($parts -contains $Dir) { $parts = @($parts | Where-Object { $_ -ne $Dir }) } else { exit 0 } }
  default { exit 2 }
}
Set-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value ($parts -join ';') -Type ExpandString
# Prévient les applications ouvertes (Explorateur) que l'environnement a changé.
Add-Type -Namespace Cockpit -Name Env -MemberDefinition '[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
$r = [UIntPtr]::Zero
[void][Cockpit.Env]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$r)
