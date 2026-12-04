// Pico de uploads simultâneos: vários usuários virtuais enviam vídeos reais ao mesmo tempo.
// Ao final, confere que nenhum vídeo se perdeu (todos em CONCLUIDO) e que as DLQs estão vazias.
import http from 'k6/http';
import { check, fail, sleep } from 'k6';
import encoding from 'k6/encoding';
import { Counter, Gauge, Rate } from 'k6/metrics';

const AUTH_URL = (__ENV.AUTH_URL || 'http://localhost:8081').replace(/\/$/, '');
const VIDEO_URL = (__ENV.VIDEO_URL || 'http://localhost:8082').replace(/\/$/, '');
const MAILPIT_URL = (__ENV.MAILPIT_URL || 'http://localhost:8025').replace(/\/$/, '');
const MINIO_URL_INTERNA = (__ENV.MINIO_URL_INTERNA || '').replace(/\/$/, '');
const RABBITMQ_API = (__ENV.RABBITMQ_API || 'http://localhost:15672').replace(/\/$/, '');
const RABBITMQ_VHOST = __ENV.RABBITMQ_VHOST || 'videonet';
const VUS = Number(__ENV.VUS || 30);
const UPLOADS = Number(__ENV.UPLOADS || 60);
const TEMPO_LIMITE = Number(__ENV.TEMPO_LIMITE_SEGUNDOS || 600);
const SENHA = 'senhaForte123';
const DLQS = ['video.processar.dlq', 'video.eventos.dlq', 'video.notificacao.dlq'];

const amostra = open(__ENV.VIDEO_AMOSTRA || '../.dados/amostra.mp4', 'b');

const uploadsAceitos = new Counter('uploads_aceitos');
const uploadsRecusados = new Rate('uploads_recusados');
const videosNaoConcluidos = new Rate('videos_nao_concluidos');
const mensagensDlq = new Gauge('mensagens_dlq');

export const options = {
  setupTimeout: '120s',
  teardownTimeout: `${TEMPO_LIMITE + 60}s`,
  scenarios: {
    pico: {
      executor: 'shared-iterations',
      // shared-iterations exige iterations >= vus.
      vus: Math.min(VUS, UPLOADS),
      iterations: UPLOADS,
      maxDuration: '5m',
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.01'],
    'http_req_duration{api:video}': ['p(95)<1000'],
    uploads_recusados: ['rate==0'],
    videos_nao_concluidos: ['rate==0'],
    mensagens_dlq: ['value==0'],
  },
};

// URLs assinadas usam o endereço público do MinIO (parte da assinatura). Dentro da rede Docker,
// a requisição vai ao endereço interno com o Host original.
function enderecoAssinado(url) {
  const [, origem, host, resto] = url.match(/^(https?:\/\/([^/]+))(.*)$/);
  return MINIO_URL_INTERNA ? { url: MINIO_URL_INTERNA + resto, host } : { url: origem + resto, host };
}

function json(corpo) {
  return { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(corpo) };
}

function autorizacao(token, extra = {}) {
  return { headers: { Authorization: `Bearer ${token}`, ...extra.headers }, tags: { api: 'video' } };
}

export function setup() {
  const email = `k6-${Date.now()}@videonet.local`;
  const cadastro = http.post(`${AUTH_URL}/auth/cadastro`, JSON.stringify({ nome: 'Carga k6', email, senha: SENHA }), json({}));
  if (cadastro.status !== 201) fail(`cadastro respondeu ${cadastro.status}`);

  let token = null;
  for (let i = 0; i < 30 && !token; i++) {
    const busca = http.get(`${MAILPIT_URL}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`).json();
    if (busca.messages && busca.messages.length > 0) {
      const texto = http.get(`${MAILPIT_URL}/api/v1/message/${busca.messages[0].ID}`).json('Text');
      const achado = texto.match(/\/auth\/confirmacao\?token=([^\s"<>]+)/);
      if (achado) token = achado[1];
    }
    if (!token) sleep(1);
  }
  if (!token) fail('e-mail de confirmação não chegou ao Mailpit');
  if (http.get(`${AUTH_URL}/auth/confirmacao?token=${token}`).status !== 200) fail('confirmação recusada');

  const login = http.post(`${AUTH_URL}/auth/login`, JSON.stringify({ email, senha: SENHA }), json({}));
  if (login.status !== 200) fail(`login respondeu ${login.status}`);
  return { token: login.json('accessToken') };
}

export default function (dados) {
  const nome = `pico-${__VU}-${__ITER}.mp4`;
  const pedido = http.post(
    `${VIDEO_URL}/videos`,
    JSON.stringify({ nomeArquivo: nome, tamanhoBytes: amostra.byteLength }),
    autorizacao(dados.token, { headers: { 'Content-Type': 'application/json' } }),
  );
  if (!check(pedido, { 'POST /videos 201': (r) => r.status === 201 })) {
    uploadsRecusados.add(true);
    return;
  }
  const destino = enderecoAssinado(pedido.json('uploadUrl'));
  const envio = http.put(destino.url, amostra, {
    headers: { Host: destino.host, 'Content-Type': 'application/octet-stream' },
    tags: { api: 'minio' },
  });
  const confirmacao = envio.status === 200
    ? http.post(`${VIDEO_URL}/videos/${pedido.json('id')}/upload-concluido`, null, autorizacao(dados.token))
    : null;
  const aceito = check(envio, { 'PUT no MinIO 200': (r) => r.status === 200 })
    && check(confirmacao, { 'upload-concluido 202': (r) => r !== null && r.status === 202 });
  uploadsRecusados.add(!aceito);
  if (aceito) uploadsAceitos.add(1);
}

function profundidadeDlqs() {
  const credencial = encoding.b64encode(`${__ENV.RABBITMQ_USUARIO || 'videonet'}:${__ENV.RABBITMQ_SENHA || ''}`);
  let total = 0;
  for (const fila of DLQS) {
    const r = http.get(`${RABBITMQ_API}/api/queues/${encodeURIComponent(RABBITMQ_VHOST)}/${fila}`, {
      headers: { Authorization: `Basic ${credencial}` },
      tags: { api: 'rabbitmq' },
    });
    if (r.status !== 200) fail(`RabbitMQ respondeu ${r.status} para ${fila}`);
    total += r.json('messages');
  }
  return total;
}

export function teardown(dados) {
  const limite = Date.now() + TEMPO_LIMITE * 1000;
  let videos = [];
  let pendentes = -1;
  while (Date.now() < limite) {
    videos = http.get(`${VIDEO_URL}/videos`, autorizacao(dados.token)).json();
    pendentes = videos.filter((v) => v.status !== 'CONCLUIDO' && v.status !== 'ERRO').length;
    if (pendentes === 0) break;
    sleep(3);
  }
  const concluidos = videos.filter((v) => v.status === 'CONCLUIDO').length;
  console.log(`Vídeos aceitos: ${videos.length}; CONCLUIDO: ${concluidos}; pendentes: ${pendentes}`);
  // Cada upload aceito precisa aparecer na lista e terminar em CONCLUIDO: nenhum se perdeu.
  for (let i = 0; i < UPLOADS; i++) videosNaoConcluidos.add(i >= concluidos);
  const dlq = profundidadeDlqs();
  console.log(`Mensagens nas DLQs: ${dlq}`);
  mensagensDlq.add(dlq);
}
