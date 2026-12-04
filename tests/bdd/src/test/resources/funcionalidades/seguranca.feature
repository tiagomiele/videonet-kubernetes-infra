# language: pt
Funcionalidade: Proteção dos vídeos
  Como usuário do VideoNet
  Quero que os meus vídeos só sejam vistos por mim

  Cenário: A API de vídeos exige token
    Quando a lista de vídeos é pedida sem token
    Então a resposta tem o status 401

  Cenário: Token inválido é recusado
    Quando a lista de vídeos é pedida com um token inválido
    Então a resposta tem o status 401

  Cenário: Um usuário não enxerga o vídeo de outro
    Dado um usuário autenticado que enviou um vídeo
    Quando outro usuário autenticado pede esse vídeo
    Então a resposta tem o status 404
    E a lista de vídeos do outro usuário está vazia
