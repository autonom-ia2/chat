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

  // "Deixar com Bia" (#3530): a agente de IA atende já.
  deixarComAgente(id) {
    return axios.post(`${this.url}/${id}/agente`);
  }

  // "Vou atender no celular" (#3606, E1): a agente de IA espera a pessoa pegar o celular. Devolve `agente_ate` (epoch, s).
  segurarAgente(id) {
    return axios.post(`${this.url}/${id}/segurar_agente`);
  }

  // `semResposta` (#3509): o cartão da ligação feita desistiu de esperar o cliente; a conversa diz "não atendeu".
  desligar(id, { semResposta = false } = {}) {
    return axios.post(
      `${this.url}/${id}/terminate`,
      semResposta ? { sem_resposta: true } : undefined
    );
  }

  // Senha nova para voltar ao áudio (internet caiu ou a página recarregou).
  enderecoDoAudio(id) {
    return axios.post(`${this.url}/${id}/audio_token`);
  }

  // #3508: pedir de novo o resumo da ligação gravada.
  resumir(id) {
    return axios.post(`${this.url}/${id}/resumir`);
  }

  // #3530: a agente de IA não pôde atender; avisa quem administra a conta (uma vez por ligação, o servidor garante).
  avisarAdmin(id) {
    return axios.post(`${this.url}/${id}/avisar_admin`);
  }

  // `tocando`: a ligação que já está tocando para esta pessoa (#3530), em vez da que está em curso.
  ativa({ tocando = false } = {}) {
    return axios.get(
      `${this.url}/ativa`,
      tocando ? { params: { tocando: 1 } } : {}
    );
  }

  chave(inboxId) {
    return axios.get(`${this.url}/chave`, { params: { inbox_id: inboxId } });
  }

  // #3748: `trocar` liga esta caixa e desliga a outra que já atende o mesmo número (o servidor confere quem pode).
  mudarChave(inboxId, ligada, { trocar = false } = {}) {
    return axios.patch(`${this.url}/chave`, {
      inbox_id: inboxId,
      ligada,
      ...(trocar ? { trocar: true } : {}),
    });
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

  // #3509: ligar para o cliente da conversa, pela caixa dela. `ref` evita duas ligações num toque duplo.
  ligar(conversationId, ref) {
    return axios.post(this.url, { conversation_id: conversationId, ref });
  }

  // #3564: cancelou antes de o servidor ligar (a consulta do número leva alguns segundos): o pedido com este `ref` não liga.
  desistir(ref) {
    return axios.post(`${this.url}/desistir`, { ref });
  }

  // Dá para ligar? Pela conversa (topo) ou pelo contato (ficha).
  destino({ conversationId, contactId }) {
    return axios.get(`${this.url}/destino`, {
      params: { conversation_id: conversationId, contact_id: contactId },
    });
  }

  mudarLimite(inboxId, limitePorDia) {
    return axios.patch(`${this.url}/limite`, {
      inbox_id: inboxId,
      limite_por_dia: limitePorDia,
    });
  }
}

export default new LigacoesWahaAPI();
