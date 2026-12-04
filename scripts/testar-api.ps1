<#
.SYNOPSIS
  Contrato da API (Postman/Newman) contra a stack no ar: cadastro, 409, 403 antes de confirmar,
  confirmação pelo Mailpit, 401, login, 400/401/404/409/422 do Video, upload, CONCLUIDO e download.
  O Newman roda num container: só o Docker é exigido. A mesma coleção pode ser importada no Postman.
.EXAMPLE
  .\scripts\testar-api.ps1
#>
[CmdletBinding()]
param()
. (Join-Path $PSScriptRoot '_comum.ps1')

Assert-Docker
Initialize-ArquivoEnv
$cfg = Read-ArquivoEnv
$tamanho = Initialize-DadosTeste $cfg

$argumentos = Get-ArgumentosContainerTeste -ComoUsuarioAtual
$argumentos += @('-w', '/testes/postman', $script:ImagemNewman, 'run', 'videonet.postman_collection.json',
    '-e', 'videonet-local.postman_environment.json',
    '--env-var', 'authUrl=http://auth:8080', '--env-var', 'videoUrl=http://video:8080',
    '--env-var', 'mailpitUrl=http://mailpit:8025', '--env-var', 'minioUrlInterna=http://minio:9000',
    '--env-var', 'videoAmostra=/testes/.dados/amostra.mp4', '--env-var', "tamanhoAmostra=$tamanho",
    '--reporters', 'cli,junit', '--reporter-junit-export', '/testes/resultados/newman.xml',
    '--timeout-request', '15000', '--bail')

& docker @argumentos
if ($LASTEXITCODE -ne 0) { throw "Coleção Newman falhou (código $LASTEXITCODE)." }
Write-Host 'Newman OK. Resultado: tests/resultados/newman.xml' -ForegroundColor Green
