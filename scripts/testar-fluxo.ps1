<#
.SYNOPSIS
  Teste de fumaça ponta a ponta na stack no ar: cadastro, confirmação pelo Mailpit, login,
  upload de um vídeo real (CONCLUIDO + ZIP) e de um arquivo corrompido (ERRO + e-mail de aviso).
.PARAMETER Videos
  Quantidade de vídeos válidos enviados ao mesmo tempo (padrão 3).
.EXAMPLE
  .\scripts\testar-fluxo.ps1
  .\scripts\testar-fluxo.ps1 -Videos 6
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 50)] [int] $Videos = 3,
    [int] $TempoLimiteSegundos = 300,
    [string] $MailpitUrl = 'http://localhost:8025'
)
. (Join-Path $PSScriptRoot '_comum.ps1')

Initialize-ArquivoEnv
$cfg = Read-ArquivoEnv
$auth = "http://localhost:$($cfg.AUTH_PORTA)"
$video = "http://localhost:$($cfg.VIDEO_PORTA)"
$pasta = Join-Path ([IO.Path]::GetTempPath()) ("videonet-fluxo-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $pasta

function Write-Passo([string] $Texto) { Write-Host "-> $Texto" -ForegroundColor Cyan }

function Export-VideoAmostra([string] $Destino) {
    # Usa o ffmpeg da imagem do processor, para não exigir ffmpeg na máquina.
    $nome = 'videonet-amostra-' + [guid]::NewGuid().ToString('N')
    & docker run --name $nome --entrypoint ffmpeg $cfg.PROCESSOR_IMAGEM -loglevel error `
        -f lavfi -i 'testsrc=duration=5:size=320x240:rate=10' -pix_fmt yuv420p /tmp/amostra.mp4
    if ($LASTEXITCODE -ne 0) { throw 'Não foi possível gerar o vídeo de amostra.' }
    & docker cp "${nome}:/tmp/amostra.mp4" $Destino | Out-Null
    & docker rm $nome | Out-Null
}

function Send-Video([string] $Token, [string] $Arquivo) {
    $cabecalho = @{ Authorization = "Bearer $Token" }
    $corpo = @{ nomeArquivo = (Split-Path $Arquivo -Leaf); tamanhoBytes = (Get-Item $Arquivo).Length } | ConvertTo-Json
    $upload = Invoke-RestMethod -Method Post -Uri "$video/videos" -Headers $cabecalho -ContentType 'application/json' -Body $corpo
    $null = Invoke-WebRequest -Method Put -Uri $upload.uploadUrl -InFile $Arquivo -UseBasicParsing
    $null = Invoke-RestMethod -Method Post -Uri "$video/videos/$($upload.id)/upload-concluido" -Headers $cabecalho
    return $upload.id
}

try {
    $email = "fluxo-$([guid]::NewGuid().ToString('N').Substring(0, 8))@videonet.local"
    $senha = 'senhaForte123'

    Write-Passo "Cadastro de $email"
    $null = Invoke-RestMethod -Method Post -Uri "$auth/auth/cadastro" -ContentType 'application/json' `
        -Body (@{ nome = 'Teste Fluxo'; email = $email; senha = $senha } | ConvertTo-Json)

    Write-Passo 'Confirmação pelo link recebido no Mailpit'
    $link = $null
    for ($i = 0; $i -lt 30 -and -not $link; $i++) {
        $busca = Invoke-RestMethod -Uri "$MailpitUrl/api/v1/search?query=$([uri]::EscapeDataString("to:$email"))"
        if ($busca.messages.Count -gt 0) {
            $mensagem = Invoke-RestMethod -Uri "$MailpitUrl/api/v1/message/$($busca.messages[0].ID)"
            if ($mensagem.Text -match '(https?://\S+/auth/confirmacao\?token=[^\s"<>]+)') { $link = $Matches[1] }
        }
        if (-not $link) { Start-Sleep -Seconds 1 }
    }
    if (-not $link) { throw 'E-mail de confirmação não chegou ao Mailpit.' }
    $null = Invoke-WebRequest -Uri $link -UseBasicParsing

    Write-Passo 'Login'
    $token = (Invoke-RestMethod -Method Post -Uri "$auth/auth/login" -ContentType 'application/json' `
            -Body (@{ email = $email; senha = $senha } | ConvertTo-Json)).accessToken

    Write-Passo "Upload de $Videos vídeo(s) válido(s) e 1 arquivo corrompido"
    $amostra = Join-Path $pasta 'amostra.mp4'
    Export-VideoAmostra $amostra
    $validos = @()
    for ($i = 1; $i -le $Videos; $i++) {
        $copia = Join-Path $pasta "aula-$i.mp4"
        Copy-Item $amostra $copia
        $validos += Send-Video $token $copia
    }
    $corrompido = Join-Path $pasta 'corrompido.mp4'
    [IO.File]::WriteAllBytes($corrompido, [Text.Encoding]::ASCII.GetBytes('isto nao e um video'))
    $idErro = Send-Video $token $corrompido

    Write-Passo 'Aguardando o processamento'
    $cabecalho = @{ Authorization = "Bearer $token" }
    $limite = (Get-Date).AddSeconds($TempoLimiteSegundos)
    do {
        Start-Sleep -Seconds 3
        # No PowerShell 7 o Invoke-RestMethod devolve o array JSON como um único objeto: o pipe o desdobra.
        $lista = @(Invoke-RestMethod -Uri "$video/videos" -Headers $cabecalho | ForEach-Object { $_ })
        $pendentes = @($lista | Where-Object { $_.status -notin 'CONCLUIDO', 'ERRO' })
    } while ($pendentes.Count -gt 0 -and (Get-Date) -lt $limite)
    $lista | Select-Object nomeArquivo, status, quantidadeFrames, motivoErro | Format-Table -AutoSize
    if ($pendentes.Count -gt 0) { throw "$($pendentes.Count) vídeo(s) não terminaram em $TempoLimiteSegundos s." }

    foreach ($id in $validos) {
        $item = $lista | Where-Object { $_.id -eq $id }
        if ($item.status -ne 'CONCLUIDO') { throw "Vídeo $id terminou em $($item.status)." }
    }
    if (($lista | Where-Object { $_.id -eq $idErro }).status -ne 'ERRO') { throw 'O arquivo corrompido deveria terminar em ERRO.' }

    Write-Passo 'Download do ZIP'
    $zip = Join-Path $pasta 'frames.zip'
    $url = (Invoke-RestMethod -Uri "$video/videos/$($validos[0])/download" -Headers $cabecalho).url
    $null = Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $arquivoZip = [IO.Compression.ZipFile]::OpenRead($zip)
    try { $frames = @($arquivoZip.Entries | Where-Object { $_.Name -like '*.png' }).Count } finally { $arquivoZip.Dispose() }
    if ($frames -lt 1) { throw 'O ZIP não tem frames.' }
    Write-Host "   ZIP com $frames frame(s) PNG."

    Write-Passo 'E-mail de aviso do erro'
    $avisos = 0
    for ($i = 0; $i -lt 30 -and $avisos -lt 2; $i++) {
        $avisos = (Invoke-RestMethod -Uri "$MailpitUrl/api/v1/search?query=$([uri]::EscapeDataString("to:$email"))").messages.Count
        if ($avisos -lt 2) { Start-Sleep -Seconds 1 }
    }
    if ($avisos -lt 2) { throw 'O e-mail de aviso do erro não chegou ao Mailpit.' }

    Write-Host 'Fluxo completo OK.' -ForegroundColor Green
} finally {
    Remove-Item -Recurse -Force $pasta -ErrorAction SilentlyContinue
}
