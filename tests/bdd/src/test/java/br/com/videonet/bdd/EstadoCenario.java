package br.com.videonet.bdd;

import io.restassured.response.Response;
import java.util.ArrayList;
import java.util.List;

/** Estado compartilhado entre os passos de um mesmo cenário (injetado pelo PicoContainer). */
public class EstadoCenario {
  String email;
  ClienteVideoNet.Usuario usuario;
  ClienteVideoNet.Usuario outroUsuario;
  final List<String> videos = new ArrayList<>();
  Response resposta;

  String ultimoVideo() {
    return videos.get(videos.size() - 1);
  }
}
