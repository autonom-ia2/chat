/* global axios */
import ApiClient from './ApiClient';

// Vender na conversa (#4010): o que não é de um post só. O começo e o fim da venda ficam no cuidado (comentariosIa.js).
class VendasNoDirectAPI extends ApiClient {
  constructor() {
    super('vendas_no_direct', { accountScoped: true });
  }

  // `get()`: quem espera uma pessoa no Direct, de qualquer post, e as caixas que vendem e ficaram sem ninguém respondendo.
  // { waiting: [{ id, sale_id, kind, name, said, at, phone, best_time, direct_open, conversation_path, comment }],
  //   stopped: [{ inbox_id, entry: { action, name }, can_bring_back }],
  //   not_started: [{ kind, target_id, perfil, error, sells_text, selling }] }

  // Alguém chamou a pessoa no WhatsApp (true) ou ainda não falou com ela (false) → a mesma lista.
  marcarChamada(saleId, called) {
    return axios.put(`${this.url}/${saleId}/chamada`, { called });
  }

  // Alguém leu na tela por que a venda não começou: sai de `not_started`.
  marcarVisto({ kind, id }) {
    return axios.put(`${this.url}/visto`, { kind, target_id: id });
  }

  // Quem respondia volta ao Direct, e quem ficou esperando é respondido → { attendant: { id, name } }
  porDeVolta(inboxId, entry) {
    return axios.post(`${this.url}/volta`, { inbox_id: inboxId, entry });
  }

  // Tira o agente do Direct da caixa.
  tirarDoDirect(agentId, inboxId) {
    return axios.delete(
      `${this.baseUrl()}/autonomia/agents/${agentId}/channels/${inboxId}`
    );
  }

  // Os avisos da própria pessoa: { wants, price, direct_stopped, phone, no_phone, whatsapp, device }
  getAvisos() {
    return axios.get(`${this.baseUrl()}/avisos_da_venda`);
  }

  // Só o que mudou → o mesmo. 422 { error: 'invalid_phone' | 'company_number' }
  saveAvisos(mudancas) {
    return axios.put(`${this.baseUrl()}/avisos_da_venda`, mudancas);
  }

  // O que o agente vende: { sales: [{ care_id, kind, target_id, perfil, text, can_change }] }
  getVendasDoAgente(agentId) {
    return axios.get(`${this.baseUrl()}/autonomia/agents/${agentId}/vendas`);
  }
}

export default new VendasNoDirectAPI();
