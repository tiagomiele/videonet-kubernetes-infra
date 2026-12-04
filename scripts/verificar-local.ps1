<#
.SYNOPSIS
  Confere a stack completa: containers saudáveis, endpoints de saúde e alvos do Prometheus.
  Termina com código 1 se algo estiver fora do ar.
.EXAMPLE
  .\scripts\verificar-local.ps1
#>
[CmdletBinding()]
param(
    [string] $PastaInfra = '',
    [int] $TempoLimiteSegundos = 90
)
. (Join-Path $PSScriptRoot '_comum.ps1')

Assert-Docker
Select-PastaInfra $PastaInfra
Initialize-ArquivoEnv
$cfg = Read-ArquivoEnv
$resultados = New-Object System.Collections.Generic.List[object]
function Add-Resultado([string] $Item, [bool] $Ok, [string] $Detalhe) {
    $resultados.Add([pscustomobject]@{ Item = $Item; Ok = $(if ($Ok) { 'OK' } else { 'FALHOU' }); Detalhe = $Detalhe })
}

# Containers da aplicação (uma linha JSON por container).
$saida = & docker compose --project-directory $script:PastaCompose -f $script:ArquivoCompose --env-file $script:ArquivoEnv ps --all --format json
$containers = @($saida | Where-Object { $_ -match '^\s*\{' } | ForEach-Object { $_ | ConvertFrom-Json })
foreach ($servico in 'auth', 'video', 'processor', 'prometheus', 'grafana') {
    $doServico = @($containers | Where-Object { $_.Service -eq $servico })
    $saudaveis = @($doServico | Where-Object { $_.Health -eq 'healthy' })
    Add-Resultado "container $servico" (($doServico.Count -gt 0) -and ($saudaveis.Count -eq $doServico.Count)) "$($saudaveis.Count)/$($doServico.Count) saudáveis"
}
$replicas = @($containers | Where-Object { $_.Service -eq 'processor' }).Count

foreach ($url in @(
        "http://localhost:$($cfg.AUTH_PORTA)/actuator/health",
        "http://localhost:$($cfg.VIDEO_PORTA)/actuator/health",
        "http://localhost:$($cfg.PROMETHEUS_PORTA)/-/ready",
        "http://localhost:$($cfg.GRAFANA_PORTA)/api/health")) {
    try {
        $null = Invoke-RestMethod -Uri $url -TimeoutSec 10
        Add-Resultado $url $true 'respondeu'
    } catch {
        Add-Resultado $url $false $_.Exception.Message
    }
}

# Alvos do Prometheus: espera o primeiro scrape de todas as réplicas.
$esperados = @{ auth = 1; video = 1; processor = $replicas; rabbitmq = 1; 'rabbitmq-filas' = 1 }
$limite = (Get-Date).AddSeconds($TempoLimiteSegundos)
do {
    $porJob = @{}
    try {
        $alvos = (Invoke-RestMethod -Uri "http://localhost:$($cfg.PROMETHEUS_PORTA)/api/v1/targets?state=active" -TimeoutSec 10).data.activeTargets
        foreach ($alvo in $alvos) {
            if ($alvo.health -eq 'up') { $porJob[$alvo.labels.job] = 1 + [int]$porJob[$alvo.labels.job] }
        }
    } catch {
        Write-Verbose $_.Exception.Message
    }
    $pendentes = @($esperados.Keys | Where-Object { [int]$porJob[$_] -lt $esperados[$_] })
    if ($pendentes.Count -gt 0) { Start-Sleep -Seconds 5 }
} while ($pendentes.Count -gt 0 -and (Get-Date) -lt $limite)
foreach ($job in $esperados.Keys | Sort-Object) {
    Add-Resultado "prometheus job $job" ([int]$porJob[$job] -ge $esperados[$job]) "$([int]$porJob[$job])/$($esperados[$job]) alvos up"
}

# Infraestrutura (PostgreSQL, Redis, RabbitMQ, MinIO e Mailpit) pelo script do videonet-database-infra.
& (Join-Path $script:PastaInfra 'scripts/verificar.ps1')
Add-Resultado 'infraestrutura (videonet-database-infra)' ($LASTEXITCODE -eq 0) "verificar.ps1 terminou com código $LASTEXITCODE"

$resultados | Format-Table -AutoSize
if (@($resultados | Where-Object { $_.Ok -ne 'OK' }).Count -gt 0) {
    Write-Host 'Há itens fora do ar.' -ForegroundColor Red
    exit 1
}
Write-Host 'Stack completa saudável.' -ForegroundColor Green
