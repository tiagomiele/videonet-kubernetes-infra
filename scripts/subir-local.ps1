<#
.SYNOPSIS
  Sobe a solução VideoNet completa: infraestrutura (videonet-database-infra), Auth, Video,
  Processor, Prometheus e Grafana, e espera todos ficarem saudáveis.
.PARAMETER Build
  Compila as imagens dos serviços a partir dos repositórios clonados ao lado deste,
  em vez de usar as imagens publicadas no GHCR.
.PARAMETER Atualizar
  Baixa de novo as imagens do GHCR (e do Prometheus e do Grafana) antes de subir. Sem ele,
  só são baixadas as imagens que ainda não existem na máquina. Os dados são mantidos.
.PARAMETER Processadores
  Quantidade de réplicas do processor (padrão: PROCESSOR_REPLICAS do compose/.env).
.PARAMETER PastaInfra
  Onde está (ou será clonado) o videonet-database-infra. Padrão: pasta ao lado deste repositório.
.EXAMPLE
  .\scripts\subir-local.ps1
  .\scripts\subir-local.ps1 -Processadores 4
  .\scripts\subir-local.ps1 -Build
  .\scripts\subir-local.ps1 -Atualizar
#>
[CmdletBinding()]
param(
    [switch] $Build,
    [switch] $Atualizar,
    [ValidateRange(0, 20)] [int] $Processadores = 0,
    [string] $PastaInfra = '',
    [int] $TempoLimiteSegundos = 420
)
. (Join-Path $PSScriptRoot '_comum.ps1')

if ($Build -and $Atualizar) {
    throw 'Use -Build (compila do código) ou -Atualizar (baixa as imagens do GHCR), não os dois.'
}

Assert-Docker
Select-PastaInfra $PastaInfra
Initialize-PastaInfra

Write-Host '== 1/2 Infraestrutura (PostgreSQL, Redis, RabbitMQ, MinIO, Mailpit)' -ForegroundColor Cyan
& (Join-Path $script:PastaInfra 'scripts/subir.ps1')

Write-Host '== 2/2 Aplicação e observabilidade' -ForegroundColor Cyan
Initialize-ArquivoEnv
Initialize-ChaveJwt
$script:UsarBuild = [bool]$Build
$argumentos = @('up', '-d', '--wait', '--wait-timeout', $TempoLimiteSegundos, '--remove-orphans')
if ($Build) { $argumentos += '--build' }
elseif ($Atualizar) { $argumentos += @('--pull', 'always') }
else { $argumentos += @('--pull', 'missing') }
if ($Processadores -gt 0) { $argumentos += @('--scale', "processor=$Processadores") }
Invoke-Compose @argumentos

$cfg = Read-ArquivoEnv
Write-Host ''
Write-Host 'VideoNet no ar:' -ForegroundColor Green
@(
    [pscustomobject]@{ Servico = 'Página da demo';      Endereco = "http://localhost:$($cfg.VIDEO_PORTA)/" }
    [pscustomobject]@{ Servico = 'Video API (Swagger)'; Endereco = "http://localhost:$($cfg.VIDEO_PORTA)/swagger-ui.html" }
    [pscustomobject]@{ Servico = 'Auth API (Swagger)';  Endereco = "http://localhost:$($cfg.AUTH_PORTA)/swagger-ui.html" }
    [pscustomobject]@{ Servico = 'Mailpit (e-mails)';   Endereco = 'http://localhost:8025' }
    [pscustomobject]@{ Servico = 'RabbitMQ (painel)';   Endereco = 'http://localhost:15672' }
    [pscustomobject]@{ Servico = 'MinIO (console)';     Endereco = 'http://localhost:9001' }
    [pscustomobject]@{ Servico = 'Prometheus';          Endereco = "http://localhost:$($cfg.PROMETHEUS_PORTA)" }
    [pscustomobject]@{ Servico = 'Grafana';             Endereco = "http://localhost:$($cfg.GRAFANA_PORTA) ($($cfg.GRAFANA_USUARIO) / senha em compose/.env)" }
) | Format-Table -AutoSize
Write-Host 'Para conferir tudo: .\scripts\verificar-local.ps1'
