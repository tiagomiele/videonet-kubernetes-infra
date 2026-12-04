<#
.SYNOPSIS
  Demonstração opcional no Kubernetes local (kind): cria o cluster, instala o metrics-server,
  sobe a infraestrutura e a aplicação (processor com HPA de 2 a 6 réplicas) e abre port-forwards.
  O caminho principal da demo continua sendo o Compose (subir-local.ps1); derrube-o antes,
  porque os port-forwards usam as mesmas portas (8081, 8082, 9000 e 8025).
.PARAMETER SemPortForward
  Só aplica os manifests, sem manter os port-forwards abertos.
.EXAMPLE
  .\scripts\kind-subir.ps1
#>
[CmdletBinding()]
param(
    [string] $PastaInfra = '',
    [switch] $SemPortForward,
    [int] $TempoLimiteSegundos = 600
)
. (Join-Path $PSScriptRoot '_comum.ps1')

$cluster = 'videonet'
$pastaK8s = Join-Path $script:Raiz 'k8s'
$metricsServer = 'https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.8.0/components.yaml'

function Invoke-Kubectl {
    & kubectl --context "kind-$cluster" @args
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($args -join ' ') falhou (código $LASTEXITCODE)." }
}

# kubectl create ... --dry-run | kubectl apply: cria ou atualiza o recurso sem erro se já existir.
function Sync-Recurso([string[]] $Criar) {
    $yaml = & kubectl --context "kind-$cluster" @Criar --dry-run=client -o yaml
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($Criar -join ' ') falhou." }
    $yaml | & kubectl --context "kind-$cluster" apply -f - | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "kubectl apply de $($Criar -join ' ') falhou." }
}

Assert-Docker
foreach ($cmd in 'kind', 'kubectl') {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "$cmd não encontrado no PATH (winget install Kubernetes.kind / Kubernetes.kubectl)." }
}
Select-PastaInfra $PastaInfra
Initialize-PastaInfra
Initialize-ArquivoEnv
Initialize-ChaveJwt
$cfg = Read-ArquivoEnv

Write-Host '== 1/4 Cluster kind' -ForegroundColor Cyan
if (@(& kind get clusters) -notcontains $cluster) {
    & kind create cluster --config (Join-Path $pastaK8s 'kind/cluster.yaml') --wait 120s
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar o cluster kind.' }
}
# Imagens que já estão no Docker local entram direto no nó (evita limite de downloads do Docker Hub).
$imagens = @(Get-ChildItem (Join-Path $pastaK8s 'infra'), (Join-Path $pastaK8s 'app') -Filter *.yaml | Select-String -Pattern '^\s*image:\s*(\S+)' |
        ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
foreach ($imagem in $imagens) {
    # No PowerShell 5.1, stderr redirecionado com Stop vira erro terminante.
    & {
        $ErrorActionPreference = 'Continue'
        & docker image inspect $imagem *> $null
        if ($LASTEXITCODE -eq 0) { & kind load docker-image $imagem --name $cluster *> $null }
    }
}

Write-Host '== 2/4 metrics-server (CPU para o HPA)' -ForegroundColor Cyan
Invoke-Kubectl apply -f $metricsServer
# O kubelet do kind usa certificado autoassinado.
# Patch por arquivo: o PowerShell 5.1 remove as aspas internas de JSON passado a comandos nativos.
$patch = Join-Path $pastaK8s 'kind/metrics-server-patch.json'
$args0 = (& kubectl --context "kind-$cluster" -n kube-system get deployment metrics-server -o jsonpath='{.spec.template.spec.containers[0].args}')
if ($args0 -notmatch 'kubelet-insecure-tls') { Invoke-Kubectl -n kube-system patch deployment metrics-server --type json --patch-file $patch }

Write-Host '== 3/4 Infraestrutura' -ForegroundColor Cyan
Invoke-Kubectl apply -f (Join-Path $pastaK8s 'namespace.yaml')
# Mesmos schemas, usuários, filas e DLQs do videonet-database-infra (sem duplicar os arquivos).
Sync-Recurso @('-n', 'videonet', 'create', 'configmap', 'videonet-postgres-init',
    "--from-file=00-init.sh=$(Join-Path $script:PastaInfra 'sql/00-init.sh')",
    "--from-file=01-schemas.sql=$(Join-Path $script:PastaInfra 'sql/01-schemas.sql')")
Sync-Recurso @('-n', 'videonet', 'create', 'configmap', 'videonet-rabbitmq-definicoes',
    "--from-file=definitions.json=$(Join-Path $script:PastaInfra 'rabbitmq/definitions.json')")
# A chave vai por arquivo, não pela linha de comando (visível na lista de processos).
$arquivoChave = [System.IO.Path]::GetTempFileName()
try {
    [System.IO.File]::WriteAllText($arquivoChave, $cfg.JWT_CHAVE_PRIVADA)
    Sync-Recurso @('-n', 'videonet', 'create', 'secret', 'generic', 'videonet-jwt', "--from-file=JWT_CHAVE_PRIVADA=$arquivoChave")
} finally {
    Remove-Item $arquivoChave -Force -ErrorAction SilentlyContinue
}
# Jobs são imutáveis e rodam uma vez: recriá-los garante filas e buckets após qualquer reaplicação.
Invoke-Kubectl -n videonet delete job rabbitmq-init minio-init --ignore-not-found
Invoke-Kubectl apply -k (Join-Path $pastaK8s 'infra')
Invoke-Kubectl -n videonet rollout status deployment/postgres deployment/redis deployment/rabbitmq deployment/minio deployment/mailpit --timeout "$($TempoLimiteSegundos)s"
Invoke-Kubectl -n videonet wait --for=condition=complete job/rabbitmq-init job/minio-init --timeout "$($TempoLimiteSegundos)s"

Write-Host '== 4/4 Aplicação' -ForegroundColor Cyan
Invoke-Kubectl apply -k (Join-Path $pastaK8s 'app')
Invoke-Kubectl -n videonet rollout status deployment/auth deployment/video deployment/processor --timeout "$($TempoLimiteSegundos)s"
Invoke-Kubectl -n videonet get 'pods,hpa'

if ($SemPortForward) { return }
Write-Host ''
Write-Host 'Port-forwards abertos (Ctrl+C encerra; o cluster continua no ar):' -ForegroundColor Green
Write-Host '  Página da demo  http://localhost:8082/'
Write-Host '  Auth            http://localhost:8081/swagger-ui.html'
Write-Host '  Mailpit         http://localhost:8025'
Write-Host '  HPA             kubectl --context kind-videonet -n videonet get hpa processor -w'
$encaminhamentos = @(
    @('svc/video', '8082:8080'), @('svc/auth', '8081:8080'), @('svc/minio', '9000:9000'), @('svc/mailpit', '8025:8025'))
$processos = foreach ($e in $encaminhamentos) {
    Start-Process -FilePath 'kubectl' -NoNewWindow -PassThru -ArgumentList @(
        '--context', "kind-$cluster", '-n', 'videonet', 'port-forward', '--address', '127.0.0.1', $e[0], $e[1])
}
try {
    while (@($processos | Where-Object { -not $_.HasExited }).Count -gt 0) { Start-Sleep -Seconds 2 }
} finally {
    $processos | Where-Object { -not $_.HasExited } | ForEach-Object { Stop-Process -Id $_.Id -Force }
}
