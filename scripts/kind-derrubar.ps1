<#
.SYNOPSIS
  Remove o cluster kind da demonstração (todos os dados dele são apagados).
.EXAMPLE
  .\scripts\kind-derrubar.ps1
#>
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (@(& kind get clusters) -contains 'videonet') {
    & kind delete cluster --name videonet
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao remover o cluster kind.' }
}
Write-Host 'Cluster kind videonet removido.' -ForegroundColor Green
