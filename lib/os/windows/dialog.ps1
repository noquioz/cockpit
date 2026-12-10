# dialog.ps1 <titre> [lien] : fenêtre à champ masqué. Écrit sur la sortie standard, en UTF-8 :
# « T<valeur> » si Enregistrer, « L » si Ouvrir la page, « C » si Annuler ou fermeture.
param([Parameter(Mandatory)][string]$Titre, [string]$Lien = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Cockpit'
$form.FormBorderStyle = 'FixedDialog'
$form.StartPosition = 'CenterScreen'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.TopMost = $true
$form.ClientSize = New-Object System.Drawing.Size(460, 140)

$label = New-Object System.Windows.Forms.Label
$label.Text = $Titre
$label.AutoSize = $false
$label.Location = New-Object System.Drawing.Point(12, 12)
$label.Size = New-Object System.Drawing.Size(436, 40)
$form.Controls.Add($label)

$box = New-Object System.Windows.Forms.TextBox
$box.UseSystemPasswordChar = $true
$box.Location = New-Object System.Drawing.Point(12, 58)
$box.Size = New-Object System.Drawing.Size(436, 24)
$form.Controls.Add($box)

# Chaque bouton ferme la fenêtre avec son DialogResult, que ShowDialog() renvoie :
# OK pour Enregistrer, Retry pour Ouvrir la page, Cancel pour Annuler ou la fermeture.
function Add-Button([string]$text, [int]$x, [string]$result) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $text
  $b.Location = New-Object System.Drawing.Point($x, 100)
  $b.Size = New-Object System.Drawing.Size(130, 28)
  $b.DialogResult = $result
  $form.Controls.Add($b)
  return $b
}
$cancel = Add-Button 'Annuler' 12 'Cancel'
if ($Lien -ne '') { [void](Add-Button 'Ouvrir la page' 165 'Retry') }
$save = Add-Button 'Enregistrer' 318 'OK'
$form.AcceptButton = $save
$form.CancelButton = $cancel
$form.Add_Shown({ $form.Activate(); $box.Focus() })
$r = $form.ShowDialog()

$text = switch ($r.ToString()) { 'OK' { 'T' + $box.Text } 'Retry' { 'L' } default { 'C' } }
$bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($text)
$out = [Console]::OpenStandardOutput()
$out.Write($bytes, 0, $bytes.Length)
$out.Flush()
