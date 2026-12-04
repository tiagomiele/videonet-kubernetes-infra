package br.com.videonet.bdd;

import static org.assertj.core.api.Assertions.assertThat;

import io.cucumber.java.pt.Dado;
import io.cucumber.java.pt.E;
import io.cucumber.java.pt.Então;
import io.cucumber.java.pt.Quando;

public class PassosAutenticacao {

  private final ClienteVideoNet cliente;
  private final EstadoCenario estado;

  public PassosAutenticacao(ClienteVideoNet cliente, EstadoCenario estado) {
    this.cliente = cliente;
    this.estado = estado;
  }

  @Dado("um novo usuário cadastrado")
  public void umNovoUsuarioCadastrado() {
    estado.email = cliente.novoEmail();
    estado.resposta = cliente.cadastrar("Usuário BDD", estado.email);
    assertThat(estado.resposta.statusCode()).isEqualTo(201);
  }

  @Dado("um usuário autenticado")
  public void umUsuarioAutenticado() {
    estado.usuario = cliente.novoUsuarioAutenticado("Usuário BDD");
    estado.email = estado.usuario.email();
  }

  @Quando("ele tenta fazer login sem confirmar o e-mail")
  @Quando("ele faz login")
  public void eleFazLogin() {
    estado.resposta = cliente.login(estado.email, ClienteVideoNet.SENHA);
  }

  @Quando("ele faz login com a senha errada")
  public void eleFazLoginComSenhaErrada() {
    estado.resposta = cliente.login(estado.email, "senhaErrada999");
  }

  @Quando("ele tenta se cadastrar de novo com o mesmo e-mail")
  public void cadastroRepetido() {
    estado.resposta = cliente.cadastrar("Usuário BDD", estado.email);
  }

  @Quando("ele confirma o e-mail pelo link recebido")
  public void eleConfirmaOEmail() {
    cliente.confirmarEmail(estado.email);
  }

  @Então("a resposta tem o status {int}")
  public void aRespostaTemOStatus(int status) {
    assertThat(estado.resposta.statusCode()).isEqualTo(status);
  }

  @E("recebe um token de acesso do tipo Bearer")
  public void recebeUmToken() {
    assertThat(estado.resposta.statusCode()).isEqualTo(200);
    assertThat((String) estado.resposta.path("accessToken")).isNotBlank();
    assertThat((String) estado.resposta.path("tokenType")).isEqualTo("Bearer");
  }
}
