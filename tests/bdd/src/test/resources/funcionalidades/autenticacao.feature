# language: pt
Funcionalidade: Cadastro e login
  Como usuário do VideoNet
  Quero me cadastrar e entrar com e-mail e senha
  Para que só eu acesse os meus vídeos

  Cenário: O login só é liberado depois de confirmar o e-mail
    Dado um novo usuário cadastrado
    Quando ele tenta fazer login sem confirmar o e-mail
    Então a resposta tem o status 403
    Quando ele confirma o e-mail pelo link recebido
    E ele faz login
    Então recebe um token de acesso do tipo Bearer

  Cenário: Senha errada é recusada
    Dado um usuário autenticado
    Quando ele faz login com a senha errada
    Então a resposta tem o status 401

  Cenário: Não é possível cadastrar o mesmo e-mail duas vezes
    Dado um usuário autenticado
    Quando ele tenta se cadastrar de novo com o mesmo e-mail
    Então a resposta tem o status 409
