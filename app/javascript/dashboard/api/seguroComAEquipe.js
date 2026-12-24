/* global axios */
import ApiClient from './ApiClient';

// #4148 — por que o agente passou a pergunta sobre o seguro, e o botão que
// resolve. Tudo é da conversa (o número dela na conta). Responde
// `{ seguroComAEquipe: {...} | null }`; a recusa é 422 com `{ error }`.
class SeguroComAEquipeAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  daConversa(id) {
    return `${this.url}/${id}/seguro_com_a_equipe`;
  }

  ler(id) {
    return axios.get(this.daConversa(id));
  }

  // `acao`: 'cliente', 'confirmar', 'nao_e', 'ler', 'completar', 'anexar',
  // 'pronto', 'desfazer' ou 'tentar'. `evento`: o do estado que a tela mostrava.
  agir(id, { arquivo, ...pedido }) {
    if (!arquivo) return axios.post(this.daConversa(id), pedido);
    const corpo = new FormData();
    Object.entries(pedido).forEach(([nome, valor]) =>
      corpo.append(nome, valor)
    );
    corpo.append('arquivo', arquivo);
    return axios.post(this.daConversa(id), corpo, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  // POST: o termo pode ser um CPF, que não vai no endereço.
  clientes(id, termo) {
    return axios.post(`${this.daConversa(id)}/clientes`, { termo });
  }

  arquivos(id) {
    return axios.get(`${this.daConversa(id)}/arquivos`);
  }
}

export default new SeguroComAEquipeAPI();
