# Éditeur d'un exécutable signé (Authenticode valide), rien si la signature est absente ou invalide.
# Usage : powershell.exe -File signataire.ps1 <fichier.exe>
param([Parameter(Mandatory = $true)][string]$Fichier)
$signature = Get-AuthenticodeSignature -LiteralPath $Fichier
if ($signature.Status -eq 'Valid') {
  [Console]::Out.Write($signature.SignerCertificate.GetNameInfo('SimpleName', $false))
}
