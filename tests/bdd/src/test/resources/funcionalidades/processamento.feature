# language: pt
Funcionalidade: Processamento de vídeos
  Como usuário autenticado
  Quero enviar vídeos e baixar os frames em ZIP
  E ser avisado por e-mail quando um vídeo não puder ser processado

  Contexto:
    Dado um usuário autenticado

  Cenário: Vídeo válido termina em CONCLUIDO com o ZIP dos frames
    Quando ele envia o vídeo "aula.mp4"
    Então o vídeo termina com o status "CONCLUIDO"
    E o ZIP baixado contém os frames em PNG

  Cenário: Arquivo corrompido termina em ERRO e o usuário é avisado por e-mail
    Quando ele envia o arquivo corrompido "corrompido.mp4"
    Então o vídeo termina com o status "ERRO"
    E o motivo do erro é informado
    E o download do ZIP é recusado com o status 409
    E ele recebe o e-mail de aviso do erro com o nome do arquivo "corrompido.mp4"

  Cenário: Vários vídeos enviados ao mesmo tempo são todos processados
    Quando ele envia 5 vídeos ao mesmo tempo
    Então todos os vídeos terminam com o status "CONCLUIDO"
    E a lista do usuário mostra os 5 vídeos
