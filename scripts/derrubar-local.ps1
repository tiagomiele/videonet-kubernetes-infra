<#
.SYNOPSIS
  Para a aplicação e a infraestrutura. Com -Limpar, apaga também os volumes (dados, filas,
  arquivos e métricas). Com -SoAplicacao, mantém a infraestrutura no ar.
.EXAMPLE
  .\scripts\derrubar-local.ps1
  .\scripts\derrubar-local.ps1 -Limpar
#>
[CmdletBinding()]
param(
    [switch] $Limpar,
    [switch] $SoAplicacao,
    [string] $PastaInfra = ''
)
. (Join-Path $PSScriptRoot '_comum.ps1')

Assert-Docker
Select-PastaInfra $PastaInfra
Initialize-ArquivoEnv

if ($Limpar) { Invoke-Compose down --volumes --remove-orphans } else { Invoke-Compose down --remove-orphans }
Write-Host 'Aplicação parada.' -ForegroundColor Green

if (-not $SoAplicacao) {
    $derrubarInfra = Join-Path $script:PastaInfra 'scripts/derrubar.ps1'
    if (Test-Path $derrubarInfra) {
        & $derrubarInfra -Limpar:$Limpar
    } else {
        Write-Warning "videonet-database-infra não encontrado em $($script:PastaInfra): infraestrutura não foi parada."
    }
}
