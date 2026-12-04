package br.com.videonet.bdd;

import static org.assertj.core.api.Assertions.assertThat;

import io.cucumber.java.pt.Dado;
import io.cucumber.java.pt.E;
import io.cucumber.java.pt.Então;
import io.cucumber.java.pt.Quando;
import io.restassured.response.Response;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.stream.IntStream;

public class PassosVideos {

  private static final byte[] ARQUIVO_CORROMPIDO =
      "isto nao e um video".getBytes(StandardCharsets.US_ASCII);

  private final ClienteVideoNet cliente;
  private final EstadoCenario estado;

  public PassosVideos(ClienteVideoNet cliente, EstadoCenario estado) {
    this.cliente = cliente;
    this.estado = estado;
  }

  @Quando("ele envia o vídeo {string}")
  public void eleEnviaOVideo(String nome) {
    estado.videos.add(cliente.enviarVideo(estado.usuario.token(), nome, cliente.videoAmostra()));
  }

  @Quando("ele envia o arquivo corrompido {string}")
  public void eleEnviaOArquivoCorrompido(String nome) {
    estado.videos.add(cliente.enviarVideo(estado.usuario.token(), nome, ARQUIVO_CORROMPIDO));
  }

  @Quando("ele envia {int} vídeos ao mesmo tempo")
  public void eleEnviaVideosAoMesmoTempo(int quantidade) {
    byte[] amostra = cliente.videoAmostra();
    List<CompletableFuture<String>> envios =
        IntStream.rangeClosed(1, quantidade)
            .mapToObj(
                i ->
                    CompletableFuture.supplyAsync(
                        () ->
                            cliente.enviarVideo(
                                estado.usuario.token(), "aula-" + i + ".mp4", amostra)))
            .toList();
    envios.forEach(envio -> estado.videos.add(envio.join()));
  }

  @Então("o vídeo termina com o status {string}")
  public void oVideoTerminaComOStatus(String status) {
    estado.resposta =
        cliente.aguardarFimDoProcessamento(estado.usuario.token(), estado.ultimoVideo());
    assertThat((String) estado.resposta.path("status")).isEqualTo(status);
  }

  @Então("todos os vídeos terminam com o status {string}")
  public void todosOsVideosTerminamComOStatus(String status) {
    for (String id : estado.videos) {
      Response final_ = cliente.aguardarFimDoProcessamento(estado.usuario.token(), id);
      assertThat((String) final_.path("status")).as("status do vídeo %s", id).isEqualTo(status);
    }
  }

  @E("a lista do usuário mostra os {int} vídeos")
  public void aListaMostraOsVideos(int quantidade) {
    List<String> ids =
        cliente.listarVideos(estado.usuario.token()).then().statusCode(200).extract().path("id");
    assertThat(ids).hasSize(quantidade).containsExactlyInAnyOrderElementsOf(estado.videos);
  }

  @E("o ZIP baixado contém os frames em PNG")
  public void oZipContemOsFrames() {
    Integer frames = estado.resposta.path("quantidadeFrames");
    List<String> entradas = cliente.baixarZip(estado.usuario.token(), estado.ultimoVideo());
    assertThat(entradas).isNotEmpty().allMatch(nome -> nome.endsWith(".png"));
    assertThat(entradas).hasSize(frames);
  }

  @E("o motivo do erro é informado")
  public void oMotivoDoErroEInformado() {
    assertThat((String) estado.resposta.path("motivoErro")).isNotBlank();
  }

  @E("ele recebe o e-mail de aviso do erro com o nome do arquivo {string}")
  public void eleRecebeOEmailDeAviso(String nome) {
    // O primeiro e-mail é o de confirmação do cadastro; o segundo, o aviso do erro.
    cliente.aguardarEmails(estado.email, 2);
    assertThat(cliente.textoUltimoEmail(estado.email))
        .contains(nome)
        .contains((String) estado.resposta.path("motivoErro"));
  }

  @E("o download do ZIP é recusado com o status {int}")
  public void oDownloadERecusado(int status) {
    assertThat(
            io.restassured.RestAssured.given()
                .auth()
                .oauth2(estado.usuario.token())
                .get(
                    cliente.ambiente().videoUrl() + "/videos/" + estado.ultimoVideo() + "/download")
                .statusCode())
        .isEqualTo(status);
  }

  @Dado("um usuário autenticado que enviou um vídeo")
  public void umUsuarioQueEnviouUmVideo() {
    estado.usuario = cliente.novoUsuarioAutenticado("Dono do vídeo");
    estado.email = estado.usuario.email();
    eleEnviaOVideo("particular.mp4");
  }

  @Quando("outro usuário autenticado pede esse vídeo")
  public void outroUsuarioPedeOVideo() {
    estado.outroUsuario = cliente.novoUsuarioAutenticado("Outro usuário");
    estado.resposta = cliente.video(estado.outroUsuario.token(), estado.ultimoVideo());
  }

  @E("a lista de vídeos do outro usuário está vazia")
  public void aListaDoOutroEstaVazia() {
    List<String> ids =
        cliente
            .listarVideos(estado.outroUsuario.token())
            .then()
            .statusCode(200)
            .extract()
            .path("id");
    assertThat(ids).isEmpty();
  }

  @Quando("a lista de vídeos é pedida sem token")
  public void listaSemToken() {
    estado.resposta = cliente.listarVideosSemToken();
  }

  @Quando("a lista de vídeos é pedida com um token inválido")
  public void listaComTokenInvalido() {
    estado.resposta = cliente.listarVideos("token.invalido.assinatura");
  }
}
