package br.com.videonet.bdd;

import static io.restassured.RestAssured.given;
import static org.awaitility.Awaitility.await;

import io.restassured.http.ContentType;
import io.restassured.response.Response;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/** Chamadas HTTP à stack: Auth, Video, MinIO (URLs assinadas) e Mailpit. */
public class ClienteVideoNet {

  static final String SENHA = "senhaForte123";
  private static final Pattern LINK_CONFIRMACAO =
      Pattern.compile("/auth/confirmacao\\?token=([^\\s\"<>]+)");
  private static final Duration INTERVALO = Duration.ofSeconds(2);

  private final Ambiente ambiente = Ambiente.doSistema();

  Ambiente ambiente() {
    return ambiente;
  }

  String novoEmail() {
    return "bdd-" + UUID.randomUUID().toString().substring(0, 8) + "@videonet.local";
  }

  Response cadastrar(String nome, String email) {
    return given()
        .contentType(ContentType.JSON)
        .body(Map.of("nome", nome, "email", email, "senha", SENHA))
        .post(ambiente.authUrl() + "/auth/cadastro");
  }

  Response login(String email, String senha) {
    return given()
        .contentType(ContentType.JSON)
        .body(Map.of("email", email, "senha", senha))
        .post(ambiente.authUrl() + "/auth/login");
  }

  /** Abre o link de confirmação que chegou no Mailpit. */
  void confirmarEmail(String email) {
    String token =
        await("e-mail de confirmação para " + email)
            .atMost(Duration.ofSeconds(30))
            .pollInterval(Duration.ofSeconds(1))
            .until(() -> tokenConfirmacao(email), t -> t != null);
    given()
        .urlEncodingEnabled(false)
        .get(ambiente.authUrl() + "/auth/confirmacao?token=" + token)
        .then()
        .statusCode(200);
  }

  record Usuario(String email, String token) {}

  /** Cadastra, confirma o e-mail e faz login com um usuário novo. */
  Usuario novoUsuarioAutenticado(String nome) {
    String email = novoEmail();
    cadastrar(nome, email).then().statusCode(201);
    confirmarEmail(email);
    String token = login(email, SENHA).then().statusCode(200).extract().path("accessToken");
    return new Usuario(email, token);
  }

  /** Pede o upload, envia o arquivo direto ao MinIO e confirma. Devolve o id do vídeo. */
  String enviarVideo(String token, String nomeArquivo, byte[] conteudo) {
    Response pedido =
        given()
            .auth()
            .oauth2(token)
            .contentType(ContentType.JSON)
            .body(Map.of("nomeArquivo", nomeArquivo, "tamanhoBytes", conteudo.length))
            .post(ambiente.videoUrl() + "/videos");
    pedido.then().statusCode(201);
    String id = pedido.path("id");
    Ambiente.EnderecoAssinado destino = ambiente.enderecoAssinado(pedido.path("uploadUrl"));
    given()
        .urlEncodingEnabled(false)
        .header("Host", destino.host())
        .contentType("application/octet-stream")
        .body(conteudo)
        .put(destino.url())
        .then()
        .statusCode(200);
    given()
        .auth()
        .oauth2(token)
        .post(ambiente.videoUrl() + "/videos/" + id + "/upload-concluido")
        .then()
        .statusCode(202);
    return id;
  }

  byte[] videoAmostra() {
    try {
      return Files.readAllBytes(ambiente.videoAmostra());
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  Response video(String token, String id) {
    return given().auth().oauth2(token).get(ambiente.videoUrl() + "/videos/" + id);
  }

  Response listarVideos(String token) {
    return given().auth().oauth2(token).get(ambiente.videoUrl() + "/videos");
  }

  Response listarVideosSemToken() {
    return given().get(ambiente.videoUrl() + "/videos");
  }

  /** Espera o vídeo sair de NA_FILA/PROCESSANDO e devolve o detalhe final. */
  Response aguardarFimDoProcessamento(String token, String id) {
    return await("processamento do vídeo " + id)
        .atMost(ambiente.tempoLimite())
        .pollInterval(INTERVALO)
        .until(
            () -> video(token, id),
            r -> r.statusCode() == 200 && List.of("CONCLUIDO", "ERRO").contains(r.path("status")));
  }

  /** Baixa o ZIP pelo link assinado e devolve o nome das entradas. */
  List<String> baixarZip(String token, String id) {
    String url =
        given()
            .auth()
            .oauth2(token)
            .get(ambiente.videoUrl() + "/videos/" + id + "/download")
            .then()
            .statusCode(200)
            .extract()
            .path("url");
    Ambiente.EnderecoAssinado origem = ambiente.enderecoAssinado(url);
    byte[] zip =
        given()
            .urlEncodingEnabled(false)
            .header("Host", origem.host())
            .get(origem.url())
            .then()
            .statusCode(200)
            .extract()
            .asByteArray();
    List<String> entradas = new ArrayList<>();
    try (ZipInputStream entrada = new ZipInputStream(new ByteArrayInputStream(zip))) {
      for (ZipEntry item = entrada.getNextEntry(); item != null; item = entrada.getNextEntry()) {
        entradas.add(item.getName());
      }
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
    return entradas;
  }

  /** Assuntos dos e-mails recebidos pelo endereço, aguardando chegar a quantidade esperada. */
  List<String> aguardarEmails(String email, int quantidade) {
    return await("e-mails para " + email)
        .atMost(Duration.ofSeconds(60))
        .pollInterval(Duration.ofSeconds(1))
        .until(
            () -> buscarMensagens(email).path("messages.Subject"),
            (List<String> l) -> l.size() >= quantidade);
  }

  /** Texto do e-mail mais recente do endereço. */
  String textoUltimoEmail(String email) {
    String id = buscarMensagens(email).path("messages[0].ID");
    return given().get(ambiente.mailpitUrl() + "/api/v1/message/" + id).path("Text");
  }

  private Response buscarMensagens(String email) {
    return given().queryParam("query", "to:" + email).get(ambiente.mailpitUrl() + "/api/v1/search");
  }

  private String tokenConfirmacao(String email) {
    Response busca = buscarMensagens(email);
    List<String> ids = busca.path("messages.ID");
    if (ids == null || ids.isEmpty()) {
      return null;
    }
    String texto =
        given().get(ambiente.mailpitUrl() + "/api/v1/message/" + ids.get(0)).path("Text");
    Matcher link = LINK_CONFIRMACAO.matcher(texto);
    return link.find() ? link.group(1) : null;
  }
}
