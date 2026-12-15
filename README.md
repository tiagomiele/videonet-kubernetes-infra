# videonet-kubernetes-infra

Stack completa local da solução **VideoNet** (Hackathon Fase 5 - SOAT/FIAP): sobe os 3 serviços sobre a infraestrutura do [videonet-database-infra](https://github.com/tiagomiele/videonet-database-infra), com observabilidade (Prometheus + Grafana) e manifests Kubernetes com HPA para uma demonstração opcional no kind.

> **Documentação central da solução:** [README do videonet-video-service](https://github.com/tiagomiele/videonet-video-service#readme) (arquitetura, Saga, execução e AWS futura) e [requisitos com evidências](https://github.com/tiagomiele/videonet-video-service/blob/main/README-requisitos-obrigatorios-fase5.md).

Tudo roda na máquina local com Docker; não há provisionamento em nuvem. Cada componente local tem um equivalente gerenciado documentado para uma futura implantação na AWS.

## Repositórios da solução

| Repositório | Papel |
|---|---|
| [videonet-auth-service](https://github.com/tiagomiele/videonet-auth-service) | Cadastro com confirmação de e-mail, login (JWT RS256/JWKS) e e-mail de erro |
| [videonet-video-service](https://github.com/tiagomiele/videonet-video-service) | API de vídeos, upload direto ao MinIO, status, Saga e página da demo |
| [videonet-processor-service](https://github.com/tiagomiele/videonet-processor-service) | Extração de frames com ffmpeg, ZIP, retry e DLQ |
| [videonet-database-infra](https://github.com/tiagomiele/videonet-database-infra) | PostgreSQL, Redis, RabbitMQ, MinIO e Mailpit locais |
| [videonet-kubernetes-infra](https://github.com/tiagomiele/videonet-kubernetes-infra) | Este repositório: stack completa, observabilidade e Kubernetes |

## Pré-requisitos

- Docker Desktop (com o Docker em execução) e Git.
- Windows PowerShell 5.1 ou PowerShell 7.
- Só para o kind (opcional): `kind` e `kubectl` (`winget install Kubernetes.kind Kubernetes.kubectl`).

Os scripts procuram o `videonet-database-infra` ao lado deste repositório e o clonam se ele não existir.

## Subir a stack completa

```powershell
git clone https://github.com/tiagomiele/videonet-kubernetes-infra.git
cd videonet-kubernetes-infra
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\subir-local.ps1          # infraestrutura + aplicação + observabilidade
.\scripts\verificar-local.ps1      # containers, health checks e alvos do Prometheus
.\scripts\testar-fluxo.ps1         # teste ponta a ponta (opcional)
```

| Script | O que faz |
|---|---|
| `subir-local.ps1` | Sobe a infraestrutura (`subir.ps1` do database-infra) e depois Auth, Video, Processor, Prometheus e Grafana, esperando todos ficarem saudáveis |
| `subir-local.ps1 -Processadores 4` | Mesmo, com 4 réplicas do processor (padrão: `PROCESSOR_REPLICAS=2`) |
| `subir-local.ps1 -Build` | Compila as imagens a partir dos repositórios clonados ao lado, em vez de usar as do GHCR |
| `subir-local.ps1 -Atualizar` | Baixa de novo as imagens `:latest` do GHCR antes de subir (sem ele, só baixa as que faltam). Recria só os containers com imagem nova e mantém os dados |
| `verificar-local.ps1` | Confere containers, endpoints de saúde e se o Prometheus coleta cada réplica; sai com código 1 se algo falhar |
| `testar-fluxo.ps1` | Cadastra e confirma um usuário pelo Mailpit, envia 3 vídeos e 1 arquivo corrompido ao mesmo tempo, espera `CONCLUIDO`/`ERRO`, baixa o ZIP e confere o e-mail de erro |
| `derrubar-local.ps1` | Para aplicação e infraestrutura (`-Limpar` apaga também os volumes; `-SoAplicacao` mantém a infraestrutura) |

Na primeira subida o script cria `compose/.env` a partir de `compose/.env.example` e grava nele uma chave RSA nova para assinar os JWT. Esse arquivo não vai para o Git; como a chave fica salva, os tokens continuam válidos depois de um restart.

### Endereços (todos só em 127.0.0.1)

| Serviço | URL | Login |
|---|---|---|
| Página da demo | http://localhost:8082/ | cadastro na própria página |
| Video API (Swagger) | http://localhost:8082/swagger-ui.html | token do login |
| Auth API (Swagger) | http://localhost:8081/swagger-ui.html | - |
| Mailpit (e-mails de confirmação e de erro) | http://localhost:8025 | - |
| RabbitMQ (painel) | http://localhost:15672 | `RABBITMQ_USER` / `RABBITMQ_PASSWORD` do database-infra |
| MinIO (console) | http://localhost:9001 | `MINIO_ROOT_USER` / `MINIO_ROOT_PASSWORD` do database-infra |
| Prometheus | http://localhost:9090 | - |
| Grafana | http://localhost:3000 | `GRAFANA_USUARIO` / `GRAFANA_SENHA` de `compose/.env` (padrão `admin` / `local-grafana`) |

As credenciais são só do ambiente local.

### Configuração (`compose/.env`)

| Variável | Padrão | Uso |
|---|---|---|
| `AUTH_IMAGEM`, `VIDEO_IMAGEM`, `PROCESSOR_IMAGEM` | `ghcr.io/tiagomiele/...:latest` | Imagens publicadas pelo CD de cada serviço |
| `AUTH_PORTA`, `VIDEO_PORTA`, `PROMETHEUS_PORTA`, `GRAFANA_PORTA` | 8081, 8082, 9090, 3000 | Portas no host |
| `PROCESSOR_REPLICAS` | 2 | Réplicas do processor |
| `PROCESSOR_CONCORRENCIA` | `2-4` | Consumidores por réplica (mínimo-máximo) |
| `FFMPEG_TIMEOUT` | `10m` | Tempo máximo do ffmpeg por vídeo |
| `JWT_CHAVE_PRIVADA` | gerada pelo script | Chave RSA PKCS#8 (Base64) que assina os JWT |

As credenciais da infraestrutura (banco, Redis, RabbitMQ e MinIO) vêm do `compose/.env` do database-infra, para os dois Compose usarem os mesmos valores.

## Testes de ponta a ponta

Com a stack no ar (`subir-local.ps1`), três conjuntos de testes rodam em containers na rede `videonet`. Só o Docker é exigido; não é preciso instalar Java, Node ou k6. O vídeo de amostra (5 s) é gerado uma vez em `tests/.dados/` com o ffmpeg da imagem do processor.

| Script | Ferramenta | O que confere | Relatório |
|---|---|---|---|
| `.\scripts\testar-bdd.ps1` | Cucumber (Gherkin em português, [tests/bdd](tests/bdd)) | Cadastro com confirmação pelo Mailpit e login (403 antes de confirmar, 401, 409); vídeo válido até `CONCLUIDO` com o ZIP de PNGs; arquivo corrompido até `ERRO` com motivo, 409 no download e e-mail de aviso; 5 vídeos ao mesmo tempo; 401 sem token ou com token inválido; 404 para vídeo de outro usuário | `tests/bdd/target/cucumber/relatorio.html` e `resultado.xml` |
| `.\scripts\testar-api.ps1` | Postman/Newman ([tests/postman](tests/postman)) | Contrato da API: JWKS, cadastro, 409, 403, confirmação, 400, 401, login, 400 (extensão e tamanho), 422 (confirmar sem arquivo), 409 (download antes de concluir), 404, upload, `CONCLUIDO`, link do ZIP e lista | `tests/resultados/newman.xml` |
| `.\scripts\testar-carga.ps1 [-Usuarios 30] [-Uploads 60]` | k6 ([tests/k6/pico-uploads.js](tests/k6/pico-uploads.js)) | Pico de uploads simultâneos de vídeos reais. Reprova se houver mais de 1% de falhas HTTP, p95 da API acima de 1 s, upload recusado, vídeo que não chegue a `CONCLUIDO` ou mensagem em DLQ | `tests/resultados/k6-resumo.json` |

A coleção [tests/postman/videonet.postman_collection.json](tests/postman/videonet.postman_collection.json) também pode ser importada no Postman com o ambiente `videonet-local` (endereços `localhost`). No Postman, selecione o arquivo de vídeo na requisição *Envio do arquivo ao MinIO* e informe o tamanho dele em `tamanhoAmostra`.

## Escalabilidade e picos

- Cada réplica do processor consome `video.processar` com `prefetch=1` e confirma a mensagem só no fim. Um pico de uploads fica guardado na fila durável e é distribuído entre as réplicas; nada se perde se uma réplica cair no meio.
- Mais vazão: `.\scripts\subir-local.ps1 -Processadores N` (Compose) ou o HPA (Kubernetes).
- O Prometheus descobre cada réplica pelo DNS do Docker (`dns_sd_configs`), então o dashboard mostra o trabalho de cada uma.

## Observabilidade

O Prometheus coleta a cada 10 s:

| Job | Origem |
|---|---|
| `auth`, `video` | `/actuator/prometheus` de cada serviço |
| `processor` | `/actuator/prometheus` de todas as réplicas |
| `rabbitmq` | plugin Prometheus nativo do RabbitMQ (`:15692/metrics`) |
| `rabbitmq-filas` | métricas por fila (`/metrics/detailed`, vhost `videonet`): mensagens prontas, em processamento e consumidores |

O Grafana já sobe com a fonte de dados e o dashboard **VideoNet** ([observability/grafana/dashboards/videonet.json](observability/grafana/dashboards/videonet.json)) como página inicial:

- serviços no ar, mensagens em `video.processar` e nas DLQs, consumidores;
- vídeos concluídos e falhas, por minuto e na última hora;
- duração do processamento (p50, p95 e média, pelo histograma `videonet_processamento_seconds_bucket`) e processamentos por réplica;
- requisições HTTP e erros 5xx por serviço;
- heap da JVM e CPU de cada instância.

## Kubernetes (opcional, kind)

O caminho principal da demonstração é o Compose. Os manifests em `k8s/` mostram a mesma solução em Kubernetes:

| Pasta | Conteúdo |
|---|---|
| `k8s/namespace.yaml` | Namespace `videonet` com Pod Security `restricted` |
| `k8s/infra/` | PostgreSQL, Redis, RabbitMQ, MinIO e Mailpit (dados em `emptyDir`, só para demo), Jobs que criam filas/DLQs e buckets e Secret de exemplo |
| `k8s/app/` | ConfigMap, Deployments e Services de Auth, Video e Processor; HPA do processor (2 a 6 réplicas por CPU) e PodDisruptionBudget |
| `k8s/kind/cluster.yaml` | Cluster kind de 1 nó |

```powershell
.\scripts\derrubar-local.ps1     # libera as portas usadas pelos port-forwards
.\scripts\kind-subir.ps1         # cria o cluster, instala o metrics-server, aplica tudo e abre os port-forwards
kubectl --context kind-videonet -n videonet get hpa processor -w
.\scripts\kind-derrubar.ps1      # remove o cluster
```

O `kind-subir.ps1` cria os ConfigMaps de inicialização a partir de `sql/` e `rabbitmq/definitions.json` do database-infra (mesmos schemas, usuários, filas e DLQs) e o Secret `videonet-jwt` com a chave do `compose/.env`. A página fica em http://localhost:8082/, com Auth em 8081, MinIO em 9000 e Mailpit em 8025 por port-forward.

## Equivalência para uma futura implantação na AWS

| Local | AWS |
|---|---|
| Docker Compose / kind | Amazon EKS (ou ECS Fargate) |
| HPA por CPU | HPA + KEDA escalando o processor pela profundidade da fila |
| PostgreSQL / Redis | Amazon RDS for PostgreSQL / ElastiCache for Redis |
| RabbitMQ (filas + DLQ) | Amazon MQ for RabbitMQ (ou SQS com redrive para DLQ) |
| MinIO | Amazon S3 (o código já usa o AWS SDK S3) |
| Mailpit | Amazon SES |
| Prometheus / Grafana | Amazon Managed Service for Prometheus / Amazon Managed Grafana |
| Secret / `compose/.env` | AWS Secrets Manager + External Secrets Operator |
| Port-forward | Application Load Balancer (AWS Load Balancer Controller) |

## CI

Todo push e PR executa:

- **Validação:** actionlint, `docker compose config`, `kubeconform` nos manifests e PSScriptAnalyzer nos scripts.
- **Stack smoke test:** sobe tudo com as imagens do GHCR, roda `verificar-local.ps1` e `testar-fluxo.ps1` e confere as métricas de processamento no Prometheus.
- **Testes de ponta a ponta:** sobe a stack pelo GHCR e roda Newman, Cucumber e k6 (10 usuários, 20 uploads). Os relatórios ficam no artefato `relatorios-e2e`.
- **Kind smoke test:** sobe o cluster com `kind-subir.ps1` e confere o HPA lendo a CPU do processor.
- **Segurança:** Trivy (configuração) e Gitleaks.

As actions são fixadas por SHA.

## Fluxo de branches

`feature` → PR para `homolog` → PR de `homolog` para `main`.
