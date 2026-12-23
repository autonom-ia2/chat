/* global axios */
import ApiClient from './ApiClient';

// #2084/#2085 — "Este contato é" (interessado, parceiro do mercado, não é negócio, pessoa próxima):
//   GET crm/contacts/:id/relacao -> { relacao, cardsAbertos, podeEditar }
//     com a chave `agente_sabe_quem_fala` (#4009), também { marcadaEm, marcadaPor: { id, name } | null, perguntar, caixasComAgente }
//   PUT crm/contacts/:id/relacao { relacao, arquivar_cards, desfazer, marca_vista } -> { relacao, cardsArquivados, cardsNaoArquivados, marcadaEm }
//     com desfazer, também { perguntar }; com marca_vista velha, { recusada: true }, e nada é gravado
class CrmContatoRelacaoAPI extends ApiClient {
  constructor() {
    super('crm/contacts', { accountScoped: true });
  }

  show(contactId) {
    return axios.get(`${this.url}/${contactId}/relacao`);
  }

  update(contactId, { relacao, arquivarCards, desfazer, marcaVista }) {
    return axios.put(`${this.url}/${contactId}/relacao`, {
      relacao,
      arquivar_cards: arquivarCards,
      desfazer,
      marca_vista: marcaVista,
    });
  }
}

export default new CrmContatoRelacaoAPI();
