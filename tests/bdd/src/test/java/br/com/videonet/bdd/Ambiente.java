package br.com.videonet.bdd;

import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;

/**
 * Endereços da stack. Os padrões servem para rodar na máquina; o {@code testar-bdd.ps1} roda o
 * Maven num container da rede {@code videonet} e aponta para os nomes internos.
 */
record Ambiente(
    String authUrl,
    String videoUrl,
    String mailpitUrl,
    String minioUrlInterna,
    Path videoAmostra,
    Duration tempoLimite) {

  static Ambiente doSistema() {
    Path amostra = Path.of(valor("VIDEO_AMOSTRA", "../.dados/amostra.mp4"));
    if (!Files.isRegularFile(amostra)) {
      throw new IllegalStateException(
          "Vídeo de amostra não encontrado em " + amostra.toAbsolutePath() + " (VIDEO_AMOSTRA).");
    }
    return new Ambiente(
        semBarraFinal(valor("AUTH_URL", "http://localhost:8081")),
        semBarraFinal(valor("VIDEO_URL", "http://localhost:8082")),
        semBarraFinal(valor("MAILPIT_URL", "http://localhost:8025")),
        semBarraFinal(valor("MINIO_URL_INTERNA", "")),
        amostra,
        Duration.ofSeconds(Long.parseLong(valor("TEMPO_LIMITE_SEGUNDOS", "180"))));
  }

  /**
   * As URLs assinadas do MinIO usam o endereço público ({@code localhost:9000}), que entra na
   * assinatura. Dentro da rede Docker, a requisição vai para o endereço interno com o {@code Host}
   * original, e a assinatura continua válida.
   */
  EnderecoAssinado enderecoAssinado(String url) {
    URI uri = URI.create(url);
    if (minioUrlInterna.isBlank()) {
      return new EnderecoAssinado(url, uri.getAuthority());
    }
    String origem = uri.getScheme() + "://" + uri.getRawAuthority();
    return new EnderecoAssinado(
        minioUrlInterna + url.substring(origem.length()), uri.getAuthority());
  }

  record EnderecoAssinado(String url, String host) {}

  private static String valor(String nome, String padrao) {
    String valor = System.getenv(nome);
    return valor == null || valor.isBlank() ? padrao : valor;
  }

  private static String semBarraFinal(String url) {
    return url.endsWith("/") ? url.substring(0, url.length() - 1) : url;
  }
}
