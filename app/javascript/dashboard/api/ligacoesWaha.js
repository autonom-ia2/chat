/* global axios */
// Ligação de voz da caixa WAHA atendida pelo painel (#3502).
import ApiClient from './ApiClient';

class LigacoesWahaAPI extends ApiClient {
  constructor() {
    super('waha_calls', { accountScoped: true });
  }

  atender(id) {
    return axios.post(`${this.url}/${id}/accept`);
  }

  recusar(id) {
    return axios.post(`${this.url}/${id}/reject`);
  }

  desligar(id) {
    return axios.post(`${this.url}/${id}/terminate`);
  }

  // Senha nova para voltar ao áudio (internet caiu ou a página recarregou).
  enderecoDoAudio(id) {
    return axios.post(`${this.url}/${id}/audio_token`);
  }

  // #3508: pedir de novo o resumo da ligação gravada.
  resumir(id) {
    return axios.post(`${this.url}/${id}/resumir`);
  }

  ativa() {
    return axios.get(`${this.url}/ativa`);
  }

  chave(inboxId) {
    return axios.get(`${this.url}/chave`, { params: { inbox_id: inboxId } });
  }

  mudarChave(inboxId, ligada) {
    return axios.patch(`${this.url}/chave`, { inbox_id: inboxId, ligada });
  }

  // Espera com música e passar para colega (#3512).
  esperar(id) {
    return axios.post(`${this.url}/${id}/hold`);
  }

  voltarParaOCliente(id) {
    return axios.post(`${this.url}/${id}/resume`);
  }

  colegas(id) {
    return axios.get(`${this.url}/${id}/colegas`);
  }

  // modo: 'direto' | 'falar_antes'.
  passar(id, userId, modo) {
    return axios.post(`${this.url}/${id}/passagem`, { user_id: userId, modo });
  }

  // O colega: aceitar devolve o endereço do áudio; conectou avisa que o áudio abriu; recusar é "Agora não".
  // Quem passou: cancelar ("Voltar para o cliente") e concluir ("Passar a ligação para Bruno").
  passagem(id, acao) {
    return axios.post(`${this.url}/${id}/passagem/${acao}`);
  }

  musica(inboxId) {
    return axios.get(`${this.url}/musica`, { params: { inbox_id: inboxId } });
  }

  // `arquivo`: o WAV 16 kHz mono preparado no navegador (paraWav16k).
  trocarMusica(inboxId, arquivo, nome) {
    const dados = new FormData();
    dados.append('inbox_id', inboxId);
    dados.append('arquivo', arquivo, 'musica.wav');
    dados.append('nome', nome);
    return axios.put(`${this.url}/musica`, dados);
  }

  apagarMusica(inboxId) {
    return axios.delete(`${this.url}/musica`, {
      params: { inbox_id: inboxId },
    });
  }
}

export default new LigacoesWahaAPI();
