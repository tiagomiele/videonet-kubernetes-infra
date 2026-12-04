# Funções compartilhadas pelos scripts (compatível com Windows PowerShell 5.1 e PowerShell 7).
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Raiz = Split-Path -Parent $PSScriptRoot
$script:PastaCompose = Join-Path $script:Raiz 'compose'
$script:ArquivoCompose = Join-Path $script:PastaCompose 'docker-compose.yml'
$script:ArquivoComposeBuild = Join-Path $script:PastaCompose 'docker-compose.build.yml'
$script:ArquivoEnv = Join-Path $script:PastaCompose '.env'
$script:ArquivoEnvExemplo = Join-Path $script:PastaCompose '.env.example'
$script:PastaTestes = Join-Path $script:Raiz 'tests'
$script:ImagemMaven = 'maven:3.9.11-eclipse-temurin-21-alpine'
$script:ImagemNewman = 'postman/newman:6.1.3-alpine'
$script:ImagemK6 = 'grafana/k6:1.3.0'
$script:RepositorioInfra = 'https://github.com/tiagomiele/videonet-database-infra.git'
$script:UsarBuild = $false

function Get-PastaInfraPadrao {
    return Join-Path (Split-Path -Parent $script:Raiz) 'videonet-database-infra'
}

function Select-PastaInfra([string] $Pasta) {
    if ([string]::IsNullOrWhiteSpace($Pasta)) { $Pasta = Get-PastaInfraPadrao }
    $script:PastaInfra = $Pasta
    $script:ArquivoEnvInfra = Join-Path $Pasta 'compose/.env'
}

# Função simples (sem [Parameter]) para que argumentos como -d cheguem intactos ao docker.
function Invoke-Compose {
    $arquivos = @('-f', $script:ArquivoCompose)
    if ($script:UsarBuild) { $arquivos += @('-f', $script:ArquivoComposeBuild) }
    # As credenciais da infraestrutura vêm do .env do videonet-database-infra; o .env local vem depois.
    $envs = @()
    if (Test-Path $script:ArquivoEnvInfra) { $envs += @('--env-file', $script:ArquivoEnvInfra) }
    $envs += @('--env-file', $script:ArquivoEnv)
    & docker compose --project-directory $script:PastaCompose @arquivos @envs @args
    if ($LASTEXITCODE -ne 0) { throw "docker compose $($args -join ' ') falhou (código $LASTEXITCODE)." }
}

function Assert-Docker {
    # No Windows PowerShell 5.1, stderr redirecionado de um comando nativo vira erro com 'Stop'.
    $ErrorActionPreference = 'Continue'
    & docker info --format '{{.ServerVersion}}' *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Docker não está em execução. Abra o Docker Desktop e tente de novo.' }
}

function Initialize-PastaInfra {
    if (Test-Path (Join-Path $script:PastaInfra 'scripts/subir.ps1')) { return }
    Write-Host "videonet-database-infra não encontrado em $($script:PastaInfra). Clonando..."
    & git clone --depth 1 $script:RepositorioInfra $script:PastaInfra
    if ($LASTEXITCODE -ne 0) { throw "Não foi possível clonar $($script:RepositorioInfra)." }
}

function Initialize-ArquivoEnv {
    if (-not (Test-Path $script:ArquivoEnv)) {
        Copy-Item $script:ArquivoEnvExemplo $script:ArquivoEnv
        Write-Host 'Criado compose/.env a partir de compose/.env.example.'
    }
}

function Read-ArquivoEnv([string] $Arquivo = $script:ArquivoEnv) {
    $valores = @{}
    foreach ($linha in Get-Content $Arquivo) {
        $texto = $linha.Trim()
        if ($texto -eq '' -or $texto.StartsWith('#') -or -not $texto.Contains('=')) { continue }
        $partes = $texto.Split('=', 2)
        $chave = $partes[0].Trim()
        $valor = $partes[1].Trim()
        if ($valor -match '^(["''])(.*)\1(\s+#.*)?$') {
            $valor = $Matches[2]
        } else {
            $valor = ($valor -replace ' +#.*$', '').TrimEnd()
        }
        # Como no Compose, variáveis do ambiente têm prioridade sobre o .env.
        $doAmbiente = [Environment]::GetEnvironmentVariable($chave)
        if (-not [string]::IsNullOrEmpty($doAmbiente)) { $valor = $doAmbiente }
        $valores[$chave] = $valor
    }
    return $valores
}

# --- Testes de ponta a ponta (tests/): ferramentas em containers na rede videonet, só o Docker é exigido.

function Export-VideoAmostra([string] $Destino, [string] $Imagem) {
    # Usa o ffmpeg da imagem do processor, para não exigir ffmpeg na máquina.
    $nome = 'videonet-amostra-' + [guid]::NewGuid().ToString('N')
    & docker run --name $nome --entrypoint ffmpeg $Imagem -loglevel error `
        -f lavfi -i 'testsrc=duration=5:size=320x240:rate=10' -pix_fmt yuv420p /tmp/amostra.mp4
    if ($LASTEXITCODE -ne 0) { throw 'Não foi possível gerar o vídeo de amostra.' }
    & docker cp "${nome}:/tmp/amostra.mp4" $Destino | Out-Null
    & docker rm $nome | Out-Null
}

# Gera (uma vez) tests/.dados/amostra.mp4 e prepara tests/resultados. Devolve o tamanho da amostra.
function Initialize-DadosTeste([hashtable] $Cfg) {
    $dados = Join-Path $script:PastaTestes '.dados'
    $null = New-Item -ItemType Directory -Force -Path $dados, (Join-Path $script:PastaTestes 'resultados')
    $amostra = Join-Path $dados 'amostra.mp4'
    if (-not (Test-Path $amostra)) { Export-VideoAmostra $amostra $Cfg.PROCESSOR_IMAGEM }
    return (Get-Item $amostra).Length
}

# Argumentos comuns do docker run: rede videonet, pasta tests/ em /testes e os endereços internos.
# As URLs assinadas do MinIO continuam com o endereço público (parte da assinatura); os testes
# enviam para minio:9000 com o Host original.
function Get-ArgumentosContainerTeste([switch] $ComoUsuarioAtual) {
    $argumentos = @('run', '--rm', '--network', 'videonet', '-v', "$($script:PastaTestes):/testes",
        '-e', 'AUTH_URL=http://auth:8080', '-e', 'VIDEO_URL=http://video:8080',
        '-e', 'MAILPIT_URL=http://mailpit:8025', '-e', 'MINIO_URL_INTERNA=http://minio:9000',
        '-e', 'RABBITMQ_API=http://rabbitmq:15672', '-e', 'VIDEO_AMOSTRA=/testes/.dados/amostra.mp4')
    # No Linux, arquivos criados no volume ficam com o dono da máquina (no Windows não se aplica).
    if ($ComoUsuarioAtual -and [Environment]::OSVersion.Platform -eq 'Unix') {
        $argumentos += @('--user', "$(& id -u):$(& id -g)")
    }
    return $argumentos
}

# --- Chave RSA do JWT em PKCS#8 (DER montado à mão: o .NET Framework do PowerShell 5.1 não exporta PKCS#8).

function ConvertTo-DerTamanho([int] $Tamanho) {
    if ($Tamanho -lt 128) { return , [byte[]]@($Tamanho) }
    $bytes = New-Object System.Collections.Generic.List[byte]
    while ($Tamanho -gt 0) { $bytes.Insert(0, [byte]($Tamanho -band 0xFF)); $Tamanho = $Tamanho -shr 8 }
    $bytes.Insert(0, [byte](0x80 + $bytes.Count))
    return , $bytes.ToArray()
}

function ConvertTo-Der([byte] $Tag, [byte[]] $Conteudo) {
    $saida = New-Object System.Collections.Generic.List[byte]
    $saida.Add($Tag)
    $saida.AddRange([byte[]](ConvertTo-DerTamanho $Conteudo.Length))
    $saida.AddRange($Conteudo)
    return , $saida.ToArray()
}

function ConvertTo-DerInteiro([byte[]] $Valor) {
    $inicio = 0
    while ($inicio -lt $Valor.Length - 1 -and $Valor[$inicio] -eq 0) { $inicio++ }
    $bytes = New-Object System.Collections.Generic.List[byte]
    if ($Valor[$inicio] -ge 0x80) { $bytes.Add(0) }
    for ($i = $inicio; $i -lt $Valor.Length; $i++) { $bytes.Add($Valor[$i]) }
    return ConvertTo-Der 0x02 $bytes.ToArray()
}

function Join-Der([object[]] $Partes) {
    $saida = New-Object System.Collections.Generic.List[byte]
    foreach ($parte in $Partes) { $saida.AddRange([byte[]]$parte) }
    return , $saida.ToArray()
}

function Get-NovaChaveJwt {
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 2048
    try {
        $p = $rsa.ExportParameters($true)
    } finally {
        $rsa.Dispose()
    }
    $pkcs1 = ConvertTo-Der 0x30 (Join-Der @(
        (ConvertTo-DerInteiro ([byte[]]@(0))), (ConvertTo-DerInteiro $p.Modulus), (ConvertTo-DerInteiro $p.Exponent),
        (ConvertTo-DerInteiro $p.D), (ConvertTo-DerInteiro $p.P), (ConvertTo-DerInteiro $p.Q),
        (ConvertTo-DerInteiro $p.DP), (ConvertTo-DerInteiro $p.DQ), (ConvertTo-DerInteiro $p.InverseQ)))
    # AlgorithmIdentifier rsaEncryption (1.2.840.113549.1.1.1) com parâmetro NULL.
    $algoritmo = [byte[]]@(0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00)
    $pkcs8 = ConvertTo-Der 0x30 (Join-Der @((ConvertTo-DerInteiro ([byte[]]@(0))), $algoritmo, (ConvertTo-Der 0x04 $pkcs1)))
    return [Convert]::ToBase64String($pkcs8)
}

function Initialize-ChaveJwt {
    $cfg = Read-ArquivoEnv
    if ($cfg.ContainsKey('JWT_CHAVE_PRIVADA') -and -not [string]::IsNullOrWhiteSpace($cfg.JWT_CHAVE_PRIVADA)) { return }
    $chave = Get-NovaChaveJwt
    $linhas = @(Get-Content $script:ArquivoEnv | Where-Object { $_ -notmatch '^\s*JWT_CHAVE_PRIVADA\s*=' })
    $linhas += "JWT_CHAVE_PRIVADA=$chave"
    [IO.File]::WriteAllLines($script:ArquivoEnv, [string[]]$linhas, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host 'Gerada a chave RSA do JWT em compose/.env.'
}
