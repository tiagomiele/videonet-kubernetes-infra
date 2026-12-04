<#
.SYNOPSIS
  Pico de uploads simultâneos (k6) contra a stack no ar. Cada usuário virtual envia vídeos reais;
  ao final, todos precisam terminar em CONCLUIDO e as DLQs precisam estar vazias (nada se perdeu).
  O k6 roda num container: só o Docker é exigido.
.PARAMETER Usuarios
  Usuários virtuais enviando ao mesmo tempo (padrão 30).
.PARAMETER Uploads
  Total de vídeos enviados no pico (padrão 60).
.EXAMPLE
  .\scripts\testar-carga.ps1
  .\scripts\testar-carga.ps1 -Usuarios 50 -Uploads 200
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 500)] [int] $Usuarios = 30,
    [ValidateRange(1, 5000)] [int] $Uploads = 60,
    [int] $TempoLimiteSegundos = 600,
    [string] $PastaInfra = ''
)
. (Join-Path $PSScriptRoot '_comum.ps1')

Assert-Docker
Select-PastaInfra $PastaInfra
Initialize-ArquivoEnv
$cfg = Read-ArquivoEnv
$infra = Read-ArquivoEnv $script:ArquivoEnvInfra
$null = Initialize-DadosTeste $cfg

$argumentos = Get-ArgumentosContainerTeste -ComoUsuarioAtual
# A senha do RabbitMQ vai pelo ambiente do processo (-e só com o nome), não pela linha de comando.
$env:RABBITMQ_USUARIO = $infra.RABBITMQ_USER
$env:RABBITMQ_SENHA = $infra.RABBITMQ_PASSWORD
$argumentos += @('-e', 'RABBITMQ_USUARIO', '-e', 'RABBITMQ_SENHA', '-e', "RABBITMQ_VHOST=$($infra.RABBITMQ_VHOST)",
    '-e', "VUS=$Usuarios", '-e', "UPLOADS=$Uploads", '-e', "TEMPO_LIMITE_SEGUNDOS=$TempoLimiteSegundos",
    '-w', '/testes/k6', $script:ImagemK6, 'run', '--summary-export', '/testes/resultados/k6-resumo.json', 'pico-uploads.js')
try {
    & docker @argumentos
    $codigo = $LASTEXITCODE
} finally {
    Remove-Item Env:\RABBITMQ_SENHA, Env:\RABBITMQ_USUARIO -ErrorAction SilentlyContinue
}
if ($codigo -ne 0) { throw "Teste de carga reprovado (código $codigo)." }
Write-Host "Pico de $Uploads uploads com $Usuarios usuários OK. Resumo: tests/resultados/k6-resumo.json" -ForegroundColor Green
