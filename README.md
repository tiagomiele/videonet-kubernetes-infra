# videonet-kubernetes-infra

Stack completa local da solução VideoNet: integração dos serviços, observabilidade (Prometheus + Grafana) e manifests Kubernetes com HPA para o kind. Faz parte da solução **VideoNet** (Hackathon Fase 5 - SOAT/FIAP).

Tudo roda na máquina local com Docker; não há provisionamento em nuvem. Cada componente local tem um equivalente gerenciado documentado para uma futura implantação na AWS.

## O que este repositório entrega

- Stack completa com os 3 serviços e a infraestrutura de dados em um comando.
- Réplicas do processor para processar vários vídeos ao mesmo tempo.
- Prometheus coletando as métricas do Actuator e do RabbitMQ (fila e DLQ).
- Grafana com dashboards provisionados.
- Manifests Kubernetes com HPA para demonstração opcional no kind.

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `compose/` | Docker Compose da stack completa (serviços + infraestrutura) |
| `scripts/` | Scripts PowerShell `subir-local.ps1` e `derrubar-local.ps1` |
| `observability/` | Configuração do Prometheus e dashboards provisionados do Grafana |
| `k8s/` | Manifests Kubernetes e HPA (kind opcional) |
| `docs/` | Documentação e diagramas |

## Repositórios da solução

| Repositório | Papel |
|---|---|
| [videonet-auth-service](https://github.com/tiagomiele/videonet-auth-service) | Cadastro, login (JWT) e notificação de erro por e-mail |
| [videonet-video-service](https://github.com/tiagomiele/videonet-video-service) | API de vídeos, status e orquestração da Saga |
| [videonet-processor-service](https://github.com/tiagomiele/videonet-processor-service) | Extração de frames com ffmpeg e geração do ZIP |
| [videonet-database-infra](https://github.com/tiagomiele/videonet-database-infra) | PostgreSQL, Redis, RabbitMQ, MinIO e Mailpit locais |
| [videonet-kubernetes-infra](https://github.com/tiagomiele/videonet-kubernetes-infra) | Stack completa, observabilidade e manifests Kubernetes |

## CI

Todo push e PR executa: actionlint, validação dos arquivos Docker Compose (`docker compose config`), PSScriptAnalyzer nos scripts PowerShell, Trivy (configuração) e Gitleaks.

## Fluxo de branches

`feature` → PR para `homolog` → PR de `homolog` para `main`.
