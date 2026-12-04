<#
.SYNOPSIS
  Testes de aceitação (Cucumber) contra a stack no ar: cadastro e login, vídeo válido
  (CONCLUIDO + ZIP), arquivo corrompido (ERRO + e-mail), vários vídeos ao mesmo tempo e
  isolamento entre usuários. O Maven roda num container: só o Docker é exigido.
.EXAMPLE
  .\scripts\testar-bdd.ps1
#>
[CmdletBinding()]
param(
    [int] $TempoLimiteSegundos = 180
)
. (Join-Path $PSScriptRoot '_comum.ps1')

Assert-Docker
Initialize-ArquivoEnv
$cfg = Read-ArquivoEnv
$null = Initialize-DadosTeste $cfg

$argumentos = Get-ArgumentosContainerTeste
# Dependências do Maven num volume, para não baixar tudo de novo a cada execução.
$argumentos += @('-v', 'videonet-maven:/root/.m2', '-w', '/testes/bdd', '-e', "TEMPO_LIMITE_SEGUNDOS=$TempoLimiteSegundos")
$dono = ''
if ([Environment]::OSVersion.Platform -eq 'Unix') { $dono = "$(& id -u):$(& id -g)" }
$argumentos += @('-e', "DONO=$dono", $script:ImagemMaven, 'sh', '-c',
    'mvn -B -ntp test; s=$?; if [ -n "$DONO" ]; then chown -R "$DONO" target; fi; exit $s')

& docker @argumentos
$codigo = $LASTEXITCODE
Write-Host "Relatório: tests/bdd/target/cucumber/relatorio.html"
if ($codigo -ne 0) { throw "Testes Cucumber falharam (código $codigo)." }
Write-Host 'Cucumber OK.' -ForegroundColor Green
